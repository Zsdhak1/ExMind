import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../services/media_preview_service.dart';
import '../theme/node_palette.dart';
import 'markdown_node_content.dart';

/// 单条连接父子节点的世界坐标连线。
class LayoutEdge {
  const LayoutEdge({
    required this.parentId,
    required this.childId,
    required this.start,
    required this.end,
    required this.style,
    required this.depth,
    this.color,
    this.endpoint = BranchEndpointStyle.none,
    this.strokeWidth = 1.8,
    this.isVertical = false,
    this.isLeftward = false,
  });

  final String parentId;
  final String childId;
  final Offset start;
  final Offset end;
  final EdgeStyle style;
  final int depth;
  final Color? color;
  final BranchEndpointStyle endpoint;
  final double strokeWidth;
  final bool isVertical;
  final bool isLeftward;
}

/// 括号图 `{` 的单组花括号几何信息。
class BraceGroup {
  const BraceGroup({
    required this.parentId,
    required this.childIds,
    required this.parentAnchor,
    required this.bracketX,
    required this.childAnchors,
    required this.color,
    required this.strokeWidth,
  });

  final String parentId;
  final List<String> childIds;
  final Offset parentAnchor;
  final double bracketX;
  final List<Offset> childAnchors;
  final Color color;
  final double strokeWidth;
}

/// 树排引擎的完整计算结果（纯世界坐标，与视口缩放无关）。
class LayoutResult {
  const LayoutResult({
    required this.nodeRects,
    required this.edges,
    required this.braceGroups,
    required this.bounds,
    required this.depths,
    required this.taskProgressMap,
    required this.numberLabels,
    this.branchSides = const <String, int>{},
    this.wrappedFooterNodeIds = const <String>{},
  });

  final Map<String, Rect> nodeRects;
  final List<LayoutEdge> edges;
  final List<BraceGroup> braceGroups;
  final Rect bounds;
  final Map<String, int> depths;
  final Map<String, TaskProgress> taskProgressMap;
  final Map<String, String> numberLabels;
  final Map<String, int> branchSides;
  final Set<String> wrappedFooterNodeIds;

  static const LayoutResult empty = LayoutResult(
    nodeRects: <String, Rect>{},
    edges: <LayoutEdge>[],
    braceGroups: <BraceGroup>[],
    bounds: Rect.zero,
    depths: <String, int>{},
    taskProgressMap: <String, TaskProgress>{},
    numberLabels: <String, String>{},
    branchSides: <String, int>{},
    wrappedFooterNodeIds: <String>{},
  );
}

class _ChildPlacement {
  const _ChildPlacement(this.layout, this.offset);

  final _SubtreeLayout layout;
  final Offset offset;
}

class _IndexedRects {
  _IndexedRects._({
    required this.rects,
    required this.starts,
    required this.prefixMaxEnds,
  });

  factory _IndexedRects.fromRects(
    List<Rect> source, {
    required bool verticalStack,
  }) {
    final rects = List<Rect>.of(source);
    if (verticalStack) {
      rects.sort((a, b) => a.top.compareTo(b.top));
    } else {
      rects.sort((a, b) => a.left.compareTo(b.left));
    }
    final n = rects.length;
    final starts = Float64List(n);
    final prefixMaxEnds = Float64List(n);
    var maxEnd = double.negativeInfinity;
    for (var i = 0; i < n; i++) {
      final r = rects[i];
      final start = verticalStack ? r.top : r.left;
      final end = verticalStack ? r.bottom : r.right;
      starts[i] = start;
      if (end > maxEnd) maxEnd = end;
      prefixMaxEnds[i] = maxEnd;
    }
    return _IndexedRects._(
      rects: rects,
      starts: starts,
      prefixMaxEnds: prefixMaxEnds,
    );
  }

  final List<Rect> rects;
  final Float64List starts;
  final Float64List prefixMaxEnds;

  int lowerBoundPrefixMaxEnd(double threshold, double offset) {
    var lo = 0;
    var hi = prefixMaxEnds.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (prefixMaxEnds[mid] + offset <= threshold) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  int lowerBoundPrefixMaxEndPadded(
    double threshold,
    double offset,
    double pad,
  ) {
    var lo = 0;
    var hi = prefixMaxEnds.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if ((prefixMaxEnds[mid] + offset) + pad <= threshold) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  int upperBoundStart(double threshold, double offset) {
    var lo = 0;
    var hi = starts.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (starts[mid] + offset < threshold) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

class _SubtreeLayout {
  _SubtreeLayout({
    required this.nodeId,
    required this.ownRect,
    required this.autoBounds,
    required this.allBounds,
    required this.isFreeRoot,
    required this.freeSubtreeBounds,
    this.children = const <_ChildPlacement>[],
  });

  final String nodeId;
  final Rect ownRect;
  final Rect autoBounds;
  final Rect allBounds;
  final bool isFreeRoot;
  final Rect? freeSubtreeBounds;
  final List<_ChildPlacement> children;

  bool get hasFreeObstacles => freeSubtreeBounds != null;

  List<Rect>? _localRects;
  List<Rect>? _freeRects;

  List<Rect> get localRects {
    final existing = _localRects;
    if (existing != null) return existing;
    final list = <Rect>[];
    collectAllRects(Offset.zero, list);
    _localRects = list;
    return list;
  }

  List<Rect> get freeRects {
    if (!hasFreeObstacles) return const <Rect>[];
    final existing = _freeRects;
    if (existing != null) return existing;
    final list = <Rect>[];
    collectFreeRects(Offset.zero, list);
    _freeRects = list;
    return list;
  }

  void collectAllRects(Offset origin, List<Rect> out) {
    out.add(origin == Offset.zero ? ownRect : ownRect.shift(origin));
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      child.layout.collectAllRects(origin + child.offset, out);
    }
  }

  void collectFreeRects(Offset origin, List<Rect> out) {
    if (!hasFreeObstacles) return;
    if (isFreeRoot) {
      collectAllRects(origin, out);
      return;
    }
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      if (child.layout.hasFreeObstacles) {
        child.layout.collectFreeRects(origin + child.offset, out);
      }
    }
  }

  void populateFinalRects(Offset origin, Map<String, Rect> out) {
    out[nodeId] = ownRect.shift(origin);
    for (var i = 0; i < children.length; i++) {
      final child = children[i];
      child.layout.populateFinalRects(origin + child.offset, out);
    }
  }
}

/// 纯 Dart 多结构相对排版引擎：
/// - 支持 5 种结构：双向思维导图、向右逻辑图、向左逻辑图、括号图、组织结构图；
/// - 所有子节点（含自由子节点）相对于父节点定位，拖动多层父节点绝不散架；
/// - 支持紧凑布局、统一同级宽度、自动编号、显示所有笔记、分支渐细与终点箭头。
class TreeLayoutEngine {
  const TreeLayoutEngine({
    this.horizontalGap = 76.0,
    this.verticalGap = 18.0,
  });

  final double horizontalGap;
  final double verticalGap;

  static const double _freePadX = 18.0;
  static const double _freePadY = 14.0;
  static const double _autoPadX = 14.0;
  static const double _autoPadY = 14.0;
  static const int _maxSolverIterations = 28;
  static const int _escapeIterationThreshold = 14;
  static const int _maxNodeSizeCacheEntries = 2048;
  static const int _maxFooterMetaCacheEntries = 512;
  static final LinkedHashMap<_NodeSizeCacheKey, ({Size size, bool wrapFooterMeta})>
      _nodeSizeCache =
      LinkedHashMap<_NodeSizeCacheKey, ({Size size, bool wrapFooterMeta})>();
  static final LinkedHashMap<_FooterMetaCacheKey, NodeFooterMetaMetrics>
      _footerMetaCache =
      LinkedHashMap<_FooterMetaCacheKey, NodeFooterMetaMetrics>();

  /// 节点下方独立悬浮 Harness 胶囊预留的垂直空间（6px 间距 + 22px 胶囊高度）。
  static const double harnessCapsuleReserve = 28.0;

  LayoutResult compute(
    MindMapProject project, {
    Color rootPrimary = const Color(0xFF2563EB),
    String? overrideRootId,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final effectiveRootId =
        (overrideRootId != null && project.nodes.containsKey(overrideRootId))
            ? overrideRootId
            : project.rootNodeId;
    final root = project.nodes[effectiveRootId];
    if (root == null) return LayoutResult.empty;

    final cs = project.canvasStyle;
    final structure = cs.structure;
    final isOrgChart = structure == MapStructure.orgChart;
    final hGap = structure == MapStructure.brace
        ? (cs.compactLayout ? 44.0 : 62.0)
        : (cs.compactLayout ? 48.0 : horizontalGap);
    final vGap = cs.compactLayout ? 10.0 : verticalGap;
    final orgVGap = cs.compactLayout ? 44.0 : 62.0;
    final orgHGap = cs.compactLayout ? 14.0 : 24.0;

    final progressMap = project.computeAllTaskProgress();
    final sizes = <String, Size>{};
    final wrappedFooterNodeIds = <String>{};
    final depths = <String, int>{};
    final visibleChildrenMap = <String, List<String>>{};
    final numberLabels = <String, String>{};
    final branchSide = <String, int>{root.id: 0}; // 1=右, -1=左, 0=垂直/根
    final visited = <String>{};
    final claimed = <String>{root.id};

    // 1. 先自顶向下测量所有可见节点尺寸、深度与同级编号（尺寸计算与左右方位无关）
    void measureSizes(String nodeId, int depth) {
      if (!visited.add(nodeId)) return;
      final node = project.nodes[nodeId];
      if (node == null) return;

      depths[nodeId] = depth;
      final visibleChildren = node.isCollapsed
          ? const <String>[]
          : <String>[
              for (final cid in node.childrenIds)
                if (project.nodes.containsKey(cid) && claimed.add(cid)) cid,
            ];
      visibleChildrenMap[nodeId] = visibleChildren;

      for (var i = 0; i < visibleChildren.length; i++) {
        final cid = visibleChildren[i];
        final child = project.nodes[cid]!;
        final style = child.style.numberingStyle ?? NodeNumberingStyle.none;
        if (style != NodeNumberingStyle.none) {
          numberLabels[cid] = NodePalette.formatNumber(style, i + 1);
        }
      }

      final progress = progressMap[nodeId] ?? TaskProgress.empty;
      final metrics = _computeNodeMetrics(
        node,
        progress,
        isRoot: depth == 0,
        canvasStyle: cs,
        numberLabel: numberLabels[nodeId],
        textScaler: textScaler,
      );
      sizes[nodeId] = metrics.size;
      if (metrics.wrapFooterMeta) {
        wrappedFooterNodeIds.add(nodeId);
      }

      for (final cid in visibleChildren) {
        measureSizes(cid, depth + 1);
      }
    }

    measureSizes(root.id, 0);

    // 2. 统一同级主题长度（忽略已显式指定 fixedWidth 的节点）
    if (cs.uniformSiblingWidth) {
      for (final children in visibleChildrenMap.values) {
        if (children.length < 2) continue;
        var maxW = 0.0;
        for (final cid in children) {
          final w = sizes[cid]?.width ?? 0;
          if (w > maxW) maxW = w;
        }
        for (final cid in children) {
          final node = project.nodes[cid];
          final current = sizes[cid];
          if (node == null || current == null || node.style.fixedWidth != null) {
            continue;
          }
          sizes[cid] = Size(maxW, current.height);
        }
      }
    }

    // 3. 按结构与自由定位方位分配整棵子树的展开方向（父节点拖到主节点左侧时，子节点自动镜像到左侧展开；拖回右侧自动回到右侧）
    final assignedSides = <String>{};
    final supportsMirrorSide = structure == MapStructure.mindMap ||
        structure == MapStructure.logicRight ||
        structure == MapStructure.logicLeft;

    void assignBranchSides(String nodeId, int depth, int side) {
      if (!assignedSides.add(nodeId)) return;
      branchSide[nodeId] = side;
      final visibleChildren = visibleChildrenMap[nodeId] ?? const <String>[];
      if (visibleChildren.isEmpty) return;

      final parentW = sizes[nodeId]?.width ?? 0.0;

      if (depth == 0) {
        final autoUnassigned = visibleChildren
            .where((id) {
              final n = project.nodes[id]!;
              return !n.isFreePositioned && n.branchSide == null;
            })
            .toList();
        var explicitRight = 0;
        var explicitLeft = 0;
        for (final cid in visibleChildren) {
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
        final remainingRight = math.max(0, desiredRight - explicitRight);
        final rightAutoSet = autoUnassigned.take(remainingRight).toSet();

        for (final cid in visibleChildren) {
          final child = project.nodes[cid]!;
          final int nextSide;
          if (isOrgChart) {
            nextSide = 0;
          } else if (supportsMirrorSide &&
              child.isFreePositioned &&
              !child.isFloating) {
            final freePos = child.freePosition!;
            final childW = sizes[cid]?.width ?? 0.0;
            final childCenterX = freePos.dx + childW * 0.5;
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
          assignBranchSides(cid, depth + 1, nextSide);
        }
      } else {
        final inheritedSide = switch (structure) {
          MapStructure.orgChart => 0,
          MapStructure.brace => 1,
          _ => side == 0 ? 1 : side,
        };
        for (final cid in visibleChildren) {
          final child = project.nodes[cid]!;
          final int nextSide;
          if (supportsMirrorSide &&
              child.isFreePositioned &&
              !child.isFloating) {
            final freePos = child.freePosition!;
            final childW = sizes[cid]?.width ?? 0.0;
            final childCenterX = freePos.dx + childW * 0.5;
            nextSide = childCenterX < parentW * 0.5 ? -1 : 1;
          } else {
            nextSide = inheritedSide;
          }
          assignBranchSides(cid, depth + 1, nextSide);
        }
      }
    }

    assignBranchSides(
      root.id,
      0,
      isOrgChart ? 0 : (structure == MapStructure.logicLeft ? -1 : 1),
    );

    final visiting = <String>{};

    _SubtreeLayout layoutSubtree(String nodeId) {
      final node = project.nodes[nodeId]!;
      final size = sizes[nodeId]!;
      final ownRect = Rect.fromLTWH(0, 0, size.width, size.height);
      if (!visiting.add(nodeId)) {
        return _SubtreeLayout(
          nodeId: nodeId,
          ownRect: ownRect,
          autoBounds: ownRect,
          allBounds: ownRect,
          isFreeRoot: node.isFreePositioned,
          freeSubtreeBounds: node.isFreePositioned ? ownRect : null,
        );
      }
      try {
        final visibleChildren = visibleChildrenMap[nodeId] ?? const <String>[];

        if (visibleChildren.isEmpty) {
          return _SubtreeLayout(
            nodeId: nodeId,
            ownRect: ownRect,
            autoBounds: ownRect,
            allBounds: ownRect,
            isFreeRoot: node.isFreePositioned,
            freeSubtreeBounds: node.isFreePositioned ? ownRect : null,
          );
        }

        final childLayouts = <String, _SubtreeLayout>{};
        final freeChildren = <String>[];
        final autoChildren = <String>[];

        for (final childId in visibleChildren) {
          childLayouts[childId] = layoutSubtree(childId);
          if (project.nodes[childId]!.isFreePositioned) {
            freeChildren.add(childId);
          } else {
            autoChildren.add(childId);
          }
        }

        // 1. 自由子节点严格钉在相对于父节点左上角的 freePosition
        final directFreeObstacles = <Rect>[];
        Rect? directFreeBounds;
        for (final freeId in freeChildren) {
          final freePos = project.nodes[freeId]!.freePosition!;
          final childLayout = childLayouts[freeId]!;
          final shiftedBounds = childLayout.allBounds.shift(freePos);
          directFreeBounds = directFreeBounds == null
              ? shiftedBounds
              : directFreeBounds.expandToInclude(shiftedBounds);
          if (autoChildren.isNotEmpty) {
            childLayout.collectAllRects(freePos, directFreeObstacles);
          }
        }

        final autoAnchor = <String, Offset>{};
        var baseAutoBounds = ownRect;

        void stackHorizontalGroup(List<String> group, {required int side}) {
          if (group.isEmpty) return;
          var totalHeight = 0.0;
          for (var i = 0; i < group.length; i++) {
            totalHeight += childLayouts[group[i]]!.autoBounds.height;
            if (i < group.length - 1) totalHeight += vGap;
          }
          var cursorY = size.height / 2 - totalHeight / 2;
          for (final cid in group) {
            final childAutoBounds = childLayouts[cid]!.autoBounds;
            final x = side >= 0
                ? size.width + hGap - childAutoBounds.left
                : -hGap - childAutoBounds.right;
            final anchor = Offset(x, cursorY - childAutoBounds.top);
            autoAnchor[cid] = anchor;
            baseAutoBounds =
                baseAutoBounds.expandToInclude(childAutoBounds.shift(anchor));
            cursorY += childAutoBounds.height + vGap;
          }

          final hasAnyObstacle = directFreeObstacles.isNotEmpty ||
              group.any((id) => childLayouts[id]!.hasFreeObstacles);
          if (hasAnyObstacle) {
            _resolveSiblingSubtrees(
              autoChildren: group,
              childLayouts: childLayouts,
              autoAnchor: autoAnchor,
              directFreeObstacles: directFreeObstacles,
              directFreeBounds: directFreeBounds,
              verticalStack: true,
              side: side,
            );
          }
        }

        void stackOrgChartGroup(List<String> group) {
          if (group.isEmpty) return;
          var totalWidth = 0.0;
          for (var i = 0; i < group.length; i++) {
            totalWidth += childLayouts[group[i]]!.autoBounds.width;
            if (i < group.length - 1) totalWidth += orgHGap;
          }
          var cursorX = size.width / 2 - totalWidth / 2;
          final childY = size.height + orgVGap;
          for (final cid in group) {
            final childAutoBounds = childLayouts[cid]!.autoBounds;
            final anchor = Offset(
              cursorX - childAutoBounds.left,
              childY - childAutoBounds.top,
            );
            autoAnchor[cid] = anchor;
            baseAutoBounds =
                baseAutoBounds.expandToInclude(childAutoBounds.shift(anchor));
            cursorX += childAutoBounds.width + orgHGap;
          }

          final hasAnyObstacle = directFreeObstacles.isNotEmpty ||
              group.any((id) => childLayouts[id]!.hasFreeObstacles);
          if (hasAnyObstacle) {
            _resolveSiblingSubtrees(
              autoChildren: group,
              childLayouts: childLayouts,
              autoAnchor: autoAnchor,
              directFreeObstacles: directFreeObstacles,
              directFreeBounds: directFreeBounds,
              verticalStack: false,
              side: 0,
            );
          }
        }

        if (autoChildren.isNotEmpty) {
          if (isOrgChart) {
            stackOrgChartGroup(autoChildren);
          } else if (nodeId == root.id && supportsMirrorSide) {
            final rightGroup =
                autoChildren.where((id) => (branchSide[id] ?? 1) >= 0).toList();
            final leftGroup =
                autoChildren.where((id) => (branchSide[id] ?? 1) < 0).toList();
            stackHorizontalGroup(rightGroup, side: 1);
            stackHorizontalGroup(leftGroup, side: -1);
          } else {
            final side = (branchSide[nodeId] ?? 1) < 0 ? -1 : 1;
            stackHorizontalGroup(autoChildren, side: side);
          }
        }

        final placements = <_ChildPlacement>[];
        var allBounds = ownRect;
        Rect? freeSubtreeBounds = directFreeBounds;

        for (final freeId in freeChildren) {
          final freePos = project.nodes[freeId]!.freePosition!;
          final childLayout = childLayouts[freeId]!;
          placements.add(_ChildPlacement(childLayout, freePos));
          allBounds =
              allBounds.expandToInclude(childLayout.allBounds.shift(freePos));
        }

        for (final autoId in autoChildren) {
          final anchor = autoAnchor[autoId]!;
          final childLayout = childLayouts[autoId]!;
          placements.add(_ChildPlacement(childLayout, anchor));
          allBounds =
              allBounds.expandToInclude(childLayout.allBounds.shift(anchor));
          final childFreeBounds = childLayout.freeSubtreeBounds;
          if (childFreeBounds != null) {
            final shiftedFree = childFreeBounds.shift(anchor);
            freeSubtreeBounds = freeSubtreeBounds == null
                ? shiftedFree
                : freeSubtreeBounds.expandToInclude(shiftedFree);
          }
        }

        return _SubtreeLayout(
          nodeId: nodeId,
          ownRect: ownRect,
          autoBounds: baseAutoBounds,
          allBounds: allBounds,
          isFreeRoot: node.isFreePositioned,
          freeSubtreeBounds:
              node.isFreePositioned ? allBounds : freeSubtreeBounds,
          children: placements,
        );
      } finally {
        visiting.remove(nodeId);
      }
    }

    final rootLayout = layoutSubtree(root.id);
    final rootSize = sizes[root.id]!;
    final rootWorldOffset = root.isFreePositioned
        ? root.freePosition!
        : (isOrgChart
            ? Offset(-rootSize.width / 2, 0)
            : Offset(0, -rootSize.height / 2));

    final finalRects = <String, Rect>{};
    rootLayout.populateFinalRects(rootWorldOffset, finalRects);

    // 生成连线或括号组
    final edges = <LayoutEdge>[];
    final braceGroups = <BraceGroup>[];
    final topBranchIndexMap = NodePalette.buildTopBranchIndexMap(project);

    double cardBottom(Rect r, MindNode n) =>
        r.bottom - (n.harness != null ? harnessCapsuleReserve : 0.0);
    double cardCenterY(Rect r, MindNode n) => (r.top + cardBottom(r, n)) / 2;

    for (final entry in finalRects.entries) {
      final node = project.nodes[entry.key];
      if (node == null || node.isCollapsed) continue;
      final parentRect = entry.value;
      final parentDepth = depths[node.id] ?? 0;
      final parentShape = NodePalette.resolveShape(node, parentDepth);
      final isParentUnderline = parentShape == NodeShape.underline ||
          parentShape == NodeShape.doubleUnderline;

      final visibleChildren = (visibleChildrenMap[node.id] ?? const <String>[])
          .where((cid) => finalRects.containsKey(cid) && project.nodes.containsKey(cid))
          .toList();
      if (visibleChildren.isEmpty) continue;

      if (structure == MapStructure.brace) {
        final connectedChildren = visibleChildren
            .where((cid) => project.nodes[cid]?.style.edgeStyle != EdgeStyle.none)
            .toList();
        if (connectedChildren.isEmpty) continue;
        final parentAnchorY = isParentUnderline
            ? cardBottom(parentRect, node) - 1.5
            : cardCenterY(parentRect, node);
        final anchors = <Offset>[];
        for (final cid in connectedChildren) {
          final cRect = finalRects[cid]!;
          final cNode = project.nodes[cid]!;
          final cDepth = depths[cid] ?? (parentDepth + 1);
          final cShape = NodePalette.resolveShape(cNode, cDepth);
          final cUnderline =
              cShape == NodeShape.underline || cShape == NodeShape.doubleUnderline;
          anchors.add(
            Offset(
              cRect.left,
              cUnderline
                  ? cardBottom(cRect, cNode) - 1.5
                  : cardCenterY(cRect, cNode),
            ),
          );
        }
        anchors.sort((a, b) => a.dy.compareTo(b.dy));
        final firstChild = project.nodes[connectedChildren.first]!;
        final strokeW = _computeBranchStrokeWidth(
          firstChild,
          cs,
          parentDepth,
        );
        braceGroups.add(
          BraceGroup(
            parentId: node.id,
            childIds: connectedChildren,
            parentAnchor: Offset(parentRect.right, parentAnchorY),
            bracketX: parentRect.right + hGap * 0.42,
            childAnchors: anchors,
            color: NodePalette.resolveBranchColor(
              project,
              node.id,
              rootPrimary,
              topBranchIndexMap: topBranchIndexMap,
            ),
            strokeWidth: strokeW,
          ),
        );
        continue;
      }

      for (final cid in visibleChildren) {
        final childRect = finalRects[cid]!;
        final childNode = project.nodes[cid]!;
        final childDepth = depths[cid] ?? (parentDepth + 1);
        final childShape = NodePalette.resolveShape(childNode, childDepth);
        final isChildUnderline = childShape == NodeShape.underline ||
            childShape == NodeShape.doubleUnderline;

        final isLeftward = !isOrgChart &&
            (childNode.isFreePositioned
                ? childRect.center.dx < parentRect.center.dx
                : (branchSide[cid] ?? 1) < 0);

        final Offset start;
        final Offset end;
        if (isOrgChart) {
          start = Offset(parentRect.center.dx, parentRect.bottom);
          end = Offset(childRect.center.dx, childRect.top);
        } else if (isLeftward) {
          start = Offset(
            parentRect.left,
            isParentUnderline
                ? cardBottom(parentRect, node) - 1.5
                : cardCenterY(parentRect, node),
          );
          end = Offset(
            childRect.right,
            isChildUnderline
                ? cardBottom(childRect, childNode) - 1.5
                : cardCenterY(childRect, childNode),
          );
        } else {
          start = Offset(
            parentRect.right,
            isParentUnderline
                ? cardBottom(parentRect, node) - 1.5
                : cardCenterY(parentRect, node),
          );
          end = Offset(
            childRect.left,
            isChildUnderline
                ? cardBottom(childRect, childNode) - 1.5
                : cardCenterY(childRect, childNode),
          );
        }

        final edgeColor =
            NodePalette.parseHex(childNode.style.branchColorHex) ??
                NodePalette.resolveBranchColor(
                  project,
                  cid,
                  rootPrimary,
                  topBranchIndexMap: topBranchIndexMap,
                );

        edges.add(
          LayoutEdge(
            parentId: node.id,
            childId: cid,
            start: start,
            end: end,
            style: childNode.style.edgeStyle ??
                (isOrgChart ? EdgeStyle.orthogonal : EdgeStyle.bezier),
            depth: parentDepth,
            color: edgeColor,
            endpoint:
                childNode.style.branchEndpoint ?? BranchEndpointStyle.none,
            strokeWidth: _computeBranchStrokeWidth(childNode, cs, parentDepth),
            isVertical: isOrgChart,
            isLeftward: isLeftward,
          ),
        );
      }
    }

    Rect? bounds;
    for (final rect in finalRects.values) {
      bounds = bounds == null ? rect : bounds.expandToInclude(rect);
    }

    return LayoutResult(
      nodeRects: finalRects,
      edges: edges,
      braceGroups: braceGroups,
      bounds: bounds ?? Rect.zero,
      depths: depths,
      taskProgressMap: progressMap,
      numberLabels: numberLabels,
      branchSides: branchSide,
      wrappedFooterNodeIds: wrappedFooterNodeIds,
    );
  }

  double _computeBranchStrokeWidth(
    MindNode childNode,
    CanvasStyle cs,
    int parentDepth,
  ) {
    final weight = childNode.style.branchLineWeight ?? cs.globalBranchWeight;
    final tapered = childNode.style.branchTapered ?? cs.globalBranchTapered;
    var w = weight.strokeWidth;
    if (tapered) {
      w += switch (parentDepth) {
        0 => 0.85,
        1 => 0.2,
        _ => -0.3,
      };
    }
    return w.clamp(0.8, 5.2);
  }

  /// 整棵子树刚体避让（水平结构沿垂直方向避让；组织结构图沿水平方向避让）。
  void _resolveSiblingSubtrees({
    required List<String> autoChildren,
    required Map<String, _SubtreeLayout> childLayouts,
    required Map<String, Offset> autoAnchor,
    required List<Rect> directFreeObstacles,
    required Rect? directFreeBounds,
    required bool verticalStack,
    required int side,
  }) {
    final k = autoChildren.length;
    if (k == 0) return;

    final layouts = List<_SubtreeLayout>.generate(
      k,
      (i) => childLayouts[autoChildren[i]]!,
      growable: false,
    );
    final anchors = List<Offset>.generate(
      k,
      (i) => autoAnchor[autoChildren[i]]!,
      growable: false,
    );
    final baseAnchorPrimary = Float64List(k);
    final dodgeDir = Int8List(k);
    final boundsList = List<Rect>.generate(k, (i) {
      final anchor = anchors[i];
      baseAnchorPrimary[i] = verticalStack ? anchor.dy : anchor.dx;
      return layouts[i].allBounds.shift(anchor);
    }, growable: false);
    final indexedRectsList = List<_IndexedRects?>.filled(k, null);
    final siblingsWithFree = <int>[
      for (var i = 0; i < k; i++)
        if (layouts[i].hasFreeObstacles) i,
    ];

    _IndexedRects indexedRectsOf(int idx) {
      final existing = indexedRectsList[idx];
      if (existing != null) return existing;
      final built = _IndexedRects.fromRects(
        layouts[idx].localRects,
        verticalStack: verticalStack,
      );
      indexedRectsList[idx] = built;
      return built;
    }

    void updateSiblingAnchor(int idx, Offset newAnchor) {
      anchors[idx] = newAnchor;
      autoAnchor[autoChildren[idx]] = newAnchor;
      boundsList[idx] = layouts[idx].allBounds.shift(newAnchor);
    }

    final padPrimary = verticalStack ? _autoPadY : _autoPadX;

    bool boundsOverlapsPaddedFree(Rect bounds, Rect freeBounds) {
      return bounds.left < freeBounds.right + _freePadX &&
          freeBounds.left - _freePadX < bounds.right &&
          bounds.top < freeBounds.bottom + _freePadY &&
          freeBounds.top - _freePadY < bounds.bottom;
    }

    // 处理单个原始障碍物对 autoIdx 的碰撞避让；返回是否应跳出当前 autoIdx 的障碍物循环。
    bool tryResolveObstacle({
      required int autoIdx,
      required Rect rawObs,
      required int iteration,
      required void Function() onMoved,
    }) {
      final bounds = boundsList[autoIdx];
      final obsLeft = rawObs.left - _freePadX;
      final obsTop = rawObs.top - _freePadY;
      final obsRight = rawObs.right + _freePadX;
      final obsBottom = rawObs.bottom + _freePadY;

      if (bounds.right <= obsLeft ||
          obsRight <= bounds.left ||
          bounds.bottom <= obsTop ||
          obsBottom <= bounds.top) {
        return false;
      }

      final indexed = indexedRectsOf(autoIdx);
      final anchor = anchors[autoIdx];
      final ax = anchor.dx;
      final ay = anchor.dy;
      final dPrimary = verticalStack ? ay : ax;
      final qStart = verticalStack ? obsTop : obsLeft;
      final qEnd = verticalStack ? obsBottom : obsRight;

      final lo = indexed.lowerBoundPrefixMaxEnd(qStart, dPrimary);
      final hi = indexed.upperBoundStart(qEnd, dPrimary);
      if (lo >= hi) return false;

      final rects = indexed.rects;
      if (iteration >= _escapeIterationThreshold) {
        var hasOverlap = false;
        var maxEscape = 0.0;
        for (var idx = lo; idx < hi; idx++) {
          final r = rects[idx];
          final rLeft = r.left + ax;
          final rRight = r.right + ax;
          if (rRight <= obsLeft || obsRight <= rLeft) continue;
          final rTop = r.top + ay;
          final rBottom = r.bottom + ay;
          if (rBottom <= obsTop || obsBottom <= rTop) continue;
          hasOverlap = true;
          final esc = verticalStack
              ? (side < 0
                  ? (rRight - obsLeft + 2.0)
                  : (obsRight - rLeft + 2.0))
              : (obsBottom - rTop + 2.0);
          if (esc > maxEscape) maxEscape = esc;
        }
        if (!hasOverlap) return false;
        if (maxEscape > 0.1) {
          updateSiblingAnchor(
            autoIdx,
            anchor +
                (verticalStack
                    ? Offset(side < 0 ? -maxEscape : maxEscape, 0)
                    : Offset(0, maxEscape)),
          );
          dodgeDir[autoIdx] = 0;
          onMoved();
        }
        return true;
      }

      var dir = dodgeDir[autoIdx];
      if (dir == 0) {
        final obsCenterPrimary = verticalStack
            ? (obsTop + (obsBottom - obsTop) / 2.0)
            : (obsLeft + (obsRight - obsLeft) / 2.0);
        final boundsCenterPrimary =
            verticalStack ? bounds.center.dy : bounds.center.dx;
        dir = boundsCenterPrimary < obsCenterPrimary ? -1 : 1;
      }

      var hasOverlap = false;
      var extremeShift = 0.0;
      for (var idx = lo; idx < hi; idx++) {
        final r = rects[idx];
        final rLeft = r.left + ax;
        final rRight = r.right + ax;
        if (rRight <= obsLeft || obsRight <= rLeft) continue;
        final rTop = r.top + ay;
        final rBottom = r.bottom + ay;
        if (rBottom <= obsTop || obsBottom <= rTop) continue;
        hasOverlap = true;
        final shift = verticalStack
            ? (dir < 0 ? (obsTop - rBottom) : (obsBottom - rTop))
            : (dir < 0 ? (obsLeft - rRight) : (obsRight - rLeft));
        if (dir < 0 ? shift < extremeShift : shift > extremeShift) {
          extremeShift = shift;
        }
      }
      if (!hasOverlap) return false;
      if (extremeShift.abs() > 0.1) {
        updateSiblingAnchor(
          autoIdx,
          anchor +
              (verticalStack
                  ? Offset(0, extremeShift)
                  : Offset(extremeShift, 0)),
        );
        dodgeDir[autoIdx] = dir;
        onMoved();
        return true;
      }
      return false;
    }

    for (var iteration = 0; iteration < _maxSolverIterations; iteration++) {
      var anyMoved = false;

      // 步骤 A：自动子树整体避让不可移动的自由障碍
      for (var autoIdx = 0; autoIdx < k; autoIdx++) {
        final bounds = boundsList[autoIdx];
        var shouldBreak = false;

        if (directFreeBounds != null &&
            boundsOverlapsPaddedFree(bounds, directFreeBounds)) {
          for (var o = 0; o < directFreeObstacles.length; o++) {
            if (tryResolveObstacle(
              autoIdx: autoIdx,
              rawObs: directFreeObstacles[o],
              iteration: iteration,
              onMoved: () => anyMoved = true,
            )) {
              shouldBreak = true;
              break;
            }
          }
        }
        if (shouldBreak) continue;

        for (var s = 0; s < siblingsWithFree.length; s++) {
          final otherIdx = siblingsWithFree[s];
          if (otherIdx == autoIdx) continue;
          final otherAnchor = anchors[otherIdx];
          final otherFreeBounds =
              layouts[otherIdx].freeSubtreeBounds!.shift(otherAnchor);
          if (!boundsOverlapsPaddedFree(bounds, otherFreeBounds)) continue;

          final otherFreeRects = layouts[otherIdx].freeRects;
          for (var o = 0; o < otherFreeRects.length; o++) {
            if (tryResolveObstacle(
              autoIdx: autoIdx,
              rawObs: otherFreeRects[o].shift(otherAnchor),
              iteration: iteration,
              onMoved: () => anyMoved = true,
            )) {
              shouldBreak = true;
              break;
            }
          }
          if (shouldBreak) break;
        }
      }

      // 步骤 B：相邻自动子树避让碰撞（优先保护含自由子节点的兄弟不跳动）
      for (var i = 0; i < k; i++) {
        for (var j = i + 1; j < k; j++) {
          final ba = boundsList[i];
          final bb = boundsList[j];

          final boundsOverlapX =
              ba.left < bb.right + _autoPadX && bb.left < ba.right + _autoPadX;
          final boundsOverlapY =
              ba.top < bb.bottom + _autoPadY && bb.top < ba.bottom + _autoPadY;
          if (!boundsOverlapX || !boundsOverlapY) continue;

          int firstIdx;
          int secondIdx;
          final centerDiff = verticalStack
              ? (ba.center.dy - bb.center.dy)
              : (ba.center.dx - bb.center.dx);
          if (centerDiff.abs() > 0.1) {
            firstIdx = centerDiff < 0 ? i : j;
            secondIdx = centerDiff < 0 ? j : i;
          } else {
            final baseDiff = baseAnchorPrimary[i] - baseAnchorPrimary[j];
            if (baseDiff.abs() > 0.1) {
              firstIdx = baseDiff < 0 ? i : j;
              secondIdx = baseDiff < 0 ? j : i;
            } else {
              firstIdx = i <= j ? i : j;
              secondIdx = i <= j ? j : i;
            }
          }

          final idxF = indexedRectsOf(firstIdx);
          final idxS = indexedRectsOf(secondIdx);
          final af = anchors[firstIdx];
          final as = anchors[secondIdx];
          final fx = af.dx;
          final fy = af.dy;
          final sx = as.dx;
          final sy = as.dy;
          final bf = boundsList[firstIdx];
          final bs = boundsList[secondIdx];
          final fPrimary = verticalStack ? fy : fx;
          final sPrimary = verticalStack ? sy : sx;
          final bsStart = verticalStack ? bs.top : bs.left;
          final bsEnd = verticalStack ? bs.bottom : bs.right;
          final bfStart = verticalStack ? bf.top : bf.left;
          final bfEnd = verticalStack ? bf.bottom : bf.right;

          final fLo = idxF.lowerBoundPrefixMaxEndPadded(
            bsStart,
            fPrimary,
            padPrimary,
          );
          final fHi = idxF.upperBoundStart(bsEnd + padPrimary, fPrimary);
          final sLo = idxS.lowerBoundPrefixMaxEndPadded(
            bfStart,
            sPrimary,
            padPrimary,
          );
          final sHi = idxS.upperBoundStart(bfEnd + padPrimary, sPrimary);

          var needed = 0.0;
          if (fLo < fHi && sLo < sHi) {
            final fRects = idxF.rects;
            final sRects = idxS.rects;
            final sStarts = idxS.starts;
            final sPrefixMaxEnds = idxS.prefixMaxEnds;
            var sStart = sLo;
            for (var p = fLo; p < fHi; p++) {
              final rf = fRects[p];
              final rfLeft = rf.left + fx;
              final rfRight = rf.right + fx;
              final rfTop = rf.top + fy;
              final rfBottom = rf.bottom + fy;
              if (verticalStack) {
                if (rfLeft >= bs.right + _autoPadX ||
                    bs.left >= rfRight + _autoPadX) {
                  continue;
                }
              } else {
                if (rfTop >= bs.bottom + _autoPadY ||
                    bs.top >= rfBottom + _autoPadY) {
                  continue;
                }
              }

              final rfPrimaryStart = verticalStack ? rfTop : rfLeft;
              final rfPrimaryEndPadded =
                  (verticalStack ? rfBottom : rfRight) + padPrimary;

              while (sStart < sHi &&
                  (sPrefixMaxEnds[sStart] + sPrimary) + padPrimary <=
                      rfPrimaryStart) {
                sStart++;
              }

              for (var q = sStart; q < sHi; q++) {
                if (sStarts[q] + sPrimary >= rfPrimaryEndPadded) break;
                final rs = sRects[q];
                final rsLeft = rs.left + sx;
                final rsRight = rs.right + sx;
                if (rfLeft >= rsRight + _autoPadX ||
                    rsLeft >= rfRight + _autoPadX) {
                  continue;
                }
                final rsTop = rs.top + sy;
                final rsBottom = rs.bottom + sy;
                if (rfTop >= rsBottom + _autoPadY ||
                    rsTop >= rfBottom + _autoPadY) {
                  continue;
                }
                final sep = verticalStack
                    ? (rfBottom + _autoPadY) - rsTop
                    : (rfRight + _autoPadX) - rsLeft;
                if (sep > needed) needed = sep;
              }
            }
          }

          if (needed <= 0.5) continue;

          Offset delta(double amount) =>
              verticalStack ? Offset(0, amount) : Offset(amount, 0);

          final firstHasFree = layouts[firstIdx].hasFreeObstacles;
          final secondHasFree = layouts[secondIdx].hasFreeObstacles;

          if (firstHasFree && !secondHasFree) {
            updateSiblingAnchor(secondIdx, anchors[secondIdx] + delta(needed));
            dodgeDir[secondIdx] = 1;
          } else if (secondHasFree && !firstHasFree) {
            updateSiblingAnchor(firstIdx, anchors[firstIdx] + delta(-needed));
            dodgeDir[firstIdx] = -1;
          } else if (dodgeDir[firstIdx] == 1 && dodgeDir[secondIdx] != -1) {
            updateSiblingAnchor(secondIdx, anchors[secondIdx] + delta(needed));
            dodgeDir[secondIdx] = 1;
          } else if (dodgeDir[secondIdx] == -1 && dodgeDir[firstIdx] != 1) {
            updateSiblingAnchor(firstIdx, anchors[firstIdx] + delta(-needed));
            dodgeDir[firstIdx] = -1;
          } else {
            updateSiblingAnchor(
              firstIdx,
              anchors[firstIdx] + delta(-needed / 2),
            );
            updateSiblingAnchor(
              secondIdx,
              anchors[secondIdx] + delta(needed / 2),
            );
          }
          anyMoved = true;
        }
      }

      if (!anyMoved) break;
    }
  }

  static Size _measureText(
    String text, {
    required double fontSize,
    FontWeight fontWeight = FontWeight.w400,
    double height = 1.43,
    String? fontFamily,
    List<String>? fontFamilyFallback,
    List<FontFeature>? fontFeatures,
    double maxWidth = double.infinity,
    int? maxLines,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
          height: height,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFamilyFallback,
          fontFeatures: fontFeatures,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);
    final size = Size(tp.width.ceilToDouble(), tp.height.ceilToDouble());
    tp.dispose();
    return size;
  }

  /// 测量节点底部元信息行（任务进度、备注按钮、附件、自定义属性、截止日期）的单行最小宽度与换行高度。
  static NodeFooterMetaMetrics measureFooterMeta({
    required TaskProgress progress,
    required bool hasNote,
    required int attachmentCount,
    required int customPropCount,
    required String? dueDate,
    TextScaler textScaler = TextScaler.noScaling,
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    if (!progress.hasTasks &&
        !hasNote &&
        attachmentCount <= 0 &&
        customPropCount <= 0 &&
        dueDate == null) {
      return NodeFooterMetaMetrics.empty;
    }

    final taskLabel =
        progress.hasTasks ? '${progress.done}/${progress.total}' : '';
    final dueLabel = dueDate != null
        ? (dueDate.length >= 10 ? dueDate.substring(5, 10) : dueDate)
        : '';
    final cacheKey = _FooterMetaCacheKey(
      taskLabel: taskLabel,
      hasNote: hasNote,
      attachmentCount: attachmentCount,
      customPropCount: customPropCount,
      dueLabel: dueLabel,
      textScaler: textScaler,
      fontFamily: fontFamily,
    );
    final cached = _footerMetaCache.remove(cacheKey);
    if (cached != null) {
      _footerMetaCache[cacheKey] = cached;
      return cached;
    }

    final itemWidths = <double>[];
    var singleRowW = 0.0;
    var rowHeight = 0.0;

    if (progress.hasTasks) {
      final s = _measureText(
        taskLabel,
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontFeatures: const [FontFeature.tabularFigures()],
        textScaler: textScaler,
      );
      singleRowW += s.width + 6.0 + 28.0;
      itemWidths.add(s.width + 5.0 + 28.0);
      rowHeight = math.max(rowHeight, math.max(14.0, s.height));
    }

    if (hasNote) {
      const noteBtnW = 32.0;
      singleRowW += 6.0 + noteBtnW;
      itemWidths.add(noteBtnW);
      rowHeight = math.max(rowHeight, 15.0);
    }

    if (attachmentCount > 0) {
      final s = _measureText(
        '$attachmentCount',
        fontSize: 10.0,
        fontWeight: FontWeight.w600,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontFeatures: const [FontFeature.tabularFigures()],
        textScaler: textScaler,
      );
      final badgeW = 11.5 + 1.5 + s.width;
      singleRowW += 5.0 + badgeW;
      itemWidths.add(badgeW);
      rowHeight = math.max(rowHeight, math.max(11.5, s.height));
    }

    if (customPropCount > 0) {
      final s = _measureText(
        '$customPropCount',
        fontSize: 10.0,
        fontWeight: FontWeight.w600,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontFeatures: const [FontFeature.tabularFigures()],
        textScaler: textScaler,
      );
      final badgeW = 11.0 + 1.5 + s.width;
      singleRowW += 5.0 + badgeW;
      itemWidths.add(badgeW);
      rowHeight = math.max(rowHeight, math.max(11.0, s.height));
    }

    if (dueDate != null) {
      final s = _measureText(
        dueLabel,
        fontSize: 10.0,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontFeatures: const [FontFeature.tabularFigures()],
        textScaler: textScaler,
      );
      final badgeW = 11.5 + 2.0 + s.width;
      singleRowW += 5.0 + badgeW;
      itemWidths.add(badgeW);
      rowHeight = math.max(rowHeight, math.max(11.5, s.height));
    }

    if (itemWidths.isEmpty) {
      return NodeFooterMetaMetrics.empty;
    }

    final result = NodeFooterMetaMetrics(
      itemWidths: itemWidths,
      singleRowWidth: singleRowW + 6.0,
      rowHeight: rowHeight,
    );
    if (_footerMetaCache.length >= _maxFooterMetaCacheEntries) {
      _footerMetaCache.remove(_footerMetaCache.keys.first);
    }
    _footerMetaCache[cacheKey] = result;
    return result;
  }

  Size computeNodeSize(
    MindNode node,
    TaskProgress progress, {
    required bool isRoot,
    CanvasStyle canvasStyle = const CanvasStyle(),
    String? numberLabel,
    TextScaler textScaler = TextScaler.noScaling,
  }) =>
      _computeNodeMetrics(
        node,
        progress,
        isRoot: isRoot,
        canvasStyle: canvasStyle,
        numberLabel: numberLabel,
        textScaler: textScaler,
      ).size;

  ({Size size, bool wrapFooterMeta}) _computeNodeMetrics(
    MindNode node,
    TaskProgress progress, {
    required bool isRoot,
    CanvasStyle canvasStyle = const CanvasStyle(),
    String? numberLabel,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    final hasHarness = node.harness != null;
    final hasNote = node.hasNote;
    final hasFooterMeta = progress.hasTasks ||
        hasNote ||
        node.dueDate != null ||
        node.attachments.isNotEmpty ||
        node.customProps.isNotEmpty;
    final isExpandedCallout =
        node.kind == NodeKind.callout && !node.isContentCollapsed;
    final showInlineNote = hasNote &&
        !isExpandedCallout &&
        (node.isNoteExpanded || canvasStyle.showAllNotes);
    final payload = node.payload;
    final isFileInlinePreview = node.kind == NodeKind.file &&
        !node.isContentCollapsed &&
        (payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard) ==
            FileNodeDisplayMode.inlinePreview;
    final codeLineCount = node.kind == NodeKind.code && !node.isContentCollapsed
        ? (() {
            final code = payload?.codeContent ?? '';
            return code.trim().isEmpty
                ? 2
                : code.replaceAll('\r\n', '\n').split('\n').length.clamp(2, 8);
          })()
        : 0;
    final taskProgressLabel =
        progress.hasTasks ? '${progress.done}/${progress.total}' : '';
    final dueDateLabel = node.dueDate != null
        ? (node.dueDate!.length >= 10
            ? node.dueDate!.substring(5, 10)
            : node.dueDate!)
        : '';
    final cacheKey = _NodeSizeCacheKey(
      title: node.title,
      note: (showInlineNote || isExpandedCallout) ? node.note : '',
      hasNote: hasNote,
      showInlineNote: showInlineNote,
      hasHarness: hasHarness,
      hasFooterMeta: hasFooterMeta,
      taskProgressLabel: taskProgressLabel,
      attachmentCount: node.attachments.length,
      customPropCount: node.customProps.length,
      dueDateLabel: dueDateLabel,
      isRoot: isRoot,
      globalFontFamily: canvasStyle.globalFontFamily,
      showAllNotes: canvasStyle.showAllNotes,
      numberLabel: numberLabel,
      textScaler: textScaler,
      kind: node.kind,
      isContentCollapsed: node.isContentCollapsed,
      isTask: node.isTask,
      isDeliverable: node.isDeliverable,
      variant: node.style.variant,
      shape: node.style.shape,
      emoji: node.style.emoji,
      fontSize: node.style.fontSize,
      widthTier: node.style.widthTier,
      fixedWidth: node.style.fixedWidth,
      fontWeightName: node.style.fontWeightName,
      textAlign: node.style.textAlign,
      payloadDisplayWidth: payload?.displayWidth,
      imageAspect: node.kind == NodeKind.image && !node.isContentCollapsed
          ? (payload?.effectiveImageAspectRatio ?? 1.6)
          : 0.0,
      fileDisplayMode:
          node.kind == NodeKind.file ? payload?.fileDisplayMode : null,
      fileName:
          isFileInlinePreview ? (payload?.fileRef?.name ?? node.title) : null,
      fileMime: isFileInlinePreview ? payload?.fileRef?.mimeType : null,
      previewAspectRatio:
          isFileInlinePreview ? payload?.previewAspectRatio : null,
      checklistCount:
          node.kind == NodeKind.checklist && !node.isContentCollapsed
              ? (payload?.checklistItems.length ?? 0)
              : 0,
      codeLineCount: codeLineCount,
      metricHasBar: node.kind == NodeKind.metric &&
          !node.isContentCollapsed &&
          payload?.metricProgress != null,
    );
    final cached = _nodeSizeCache.remove(cacheKey);
    if (cached != null) {
      _nodeSizeCache[cacheKey] = cached;
      return cached;
    }

    final result = _computeNodeMetricsUncached(
      node,
      progress: progress,
      hasHarness: hasHarness,
      hasFooterMeta: hasFooterMeta,
      showInlineNote: showInlineNote,
      isRoot: isRoot,
      canvasStyle: canvasStyle,
      numberLabel: numberLabel,
      codeLineCount: codeLineCount,
      textScaler: textScaler,
    );
    if (_nodeSizeCache.length >= _maxNodeSizeCacheEntries) {
      _nodeSizeCache.remove(_nodeSizeCache.keys.first);
    }
    _nodeSizeCache[cacheKey] = result;
    return result;
  }

  ({Size size, bool wrapFooterMeta}) _computeNodeMetricsUncached(
    MindNode node, {
    required TaskProgress progress,
    required bool hasHarness,
    required bool hasFooterMeta,
    required bool showInlineNote,
    required bool isRoot,
    required CanvasStyle canvasStyle,
    required String? numberLabel,
    required int codeLineCount,
    required TextScaler textScaler,
  }) {
    final harnessReserve = hasHarness ? harnessCapsuleReserve : 0.0;
    final shape = NodePalette.resolveShape(node, isRoot ? 0 : 1);
    final noteFontFamily =
        NodePalette.resolveFontFamily(canvasStyle.globalFontFamily);
    final noteFontFallback =
        NodePalette.resolveFontFallback(canvasStyle.globalFontFamily);
    final footerMeta = hasFooterMeta
        ? measureFooterMeta(
            progress: progress,
            hasNote: node.hasNote,
            attachmentCount: node.attachments.length,
            customPropCount: node.customProps.length,
            dueDate: node.dueDate,
            textScaler: textScaler,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
          )
        : NodeFooterMetaMetrics.empty;

    double measureRichNoteExtraHeight(double innerCardWidth) {
      if (!showInlineNote) return 0.0;
      return measureNodeInlineNoteBox(
        node.note,
        maxContainerWidth: math.max(88.0, innerCardWidth - 20.0),
        fontFamily: noteFontFamily,
        fontFamilyFallback: noteFontFallback,
        textScaler: textScaler,
      ).height;
    }

    var richFooterWrapped = false;
    double richFooterHeight(double innerContentW) {
      if (!hasFooterMeta) return 0.0;
      final footerInnerW = math.max(48.0, innerContentW - 24.0);
      richFooterWrapped = !footerMeta.fitsSingleRow(footerInnerW);
      return math.max(24.0, footerMeta.heightForWidth(footerInnerW));
    }

    double applyAutoRichFooterWidth(
      double baseWidth, {
      required bool isExplicitWidth,
      required double maxWidth,
    }) {
      if (isExplicitWidth || !hasFooterMeta) return baseWidth;
      final needed = footerMeta.singleRowWidth + 24.0;
      return math.max(baseWidth, needed).clamp(baseWidth, maxWidth).toDouble();
    }

    ({Size size, bool wrapFooterMeta}) finishRichCard(
      double innerW,
      double innerH, {
      double? fixedOuterW,
    }) {
      if (fixedOuterW != null) {
        final outerW = hasHarness ? math.max(fixedOuterW, 212.0) : fixedOuterW;
        final outerH = NodeShapeGeometry.expandHeight(shape, innerH);
        return (
          size: Size(outerW, outerH + harnessReserve),
          wrapFooterMeta: richFooterWrapped,
        );
      }
      final expanded = NodeShapeGeometry.expandSize(
        shape,
        innerWidth: innerW,
        innerHeight: innerH,
      );
      final outerW =
          hasHarness ? math.max(expanded.width, 212.0) : expanded.width;
      return (
        size: Size(outerW, expanded.height + harnessReserve),
        wrapFooterMeta: richFooterWrapped,
      );
    }

    double richNoteContainerWidth(double baseW, {double? fixedOuterW}) {
      final candidateOuterW = fixedOuterW ?? baseW;
      final effectiveOuterW =
          hasHarness ? math.max(candidateOuterW, 212.0) : candidateOuterW;
      return fixedOuterW != null
          ? NodeShapeGeometry.availableInnerWidth(shape, effectiveOuterW)
          : effectiveOuterW;
    }

    // 富内容节点（图片 / 文件 / 清单 / 代码 / 书签 / 指标 / 标注）按形态精确计算尺寸：
    // 1) 收起收纳态：统一为极简紧凑单行胶囊，释放画布空间且跳过重媒体渲染；
    // 2) 展开态：基于已缓存尺寸/宽高比同步算出确定高度，异步加载完成绝不跳位。
    if (node.kind != NodeKind.topic) {
      const richCardPadV = 16.0 + 4.0; // NodeCard vertical padding (8*2) + border
      final fixedOuterW = node.style.fixedWidth;
      final hasExplicitRichWidth =
          node.payload?.displayWidth != null || fixedOuterW != null;

      if (node.isContentCollapsed) {
        final baseW = (fixedOuterW ?? 232.0).clamp(176.0, 320.0);
        final collapsedW = applyAutoRichFooterWidth(
          baseW,
          isExplicitWidth: fixedOuterW != null,
          maxWidth: 320.0,
        );
        final noteW = richNoteContainerWidth(
          collapsedW,
          fixedOuterW: fixedOuterW != null ? collapsedW : null,
        );
        final rowH = math.max(
          24.0,
          _measureText(
            'Ag',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textScaler: textScaler,
          ).height,
        );
        final collapsedH = math.max(44.0, richCardPadV + rowH) +
            richFooterHeight(noteW) +
            measureRichNoteExtraHeight(noteW);
        return finishRichCard(
          collapsedW,
          collapsedH,
          fixedOuterW: fixedOuterW != null ? collapsedW : null,
        );
      }

      final payload = node.payload;
      if (node.kind == NodeKind.image) {
        final hasExplicitOuterW =
            payload?.displayWidth == null && fixedOuterW != null;
        final targetW = applyAutoRichFooterWidth(
          (payload?.displayWidth ?? fixedOuterW ?? 248.0).clamp(140.0, 880.0),
          isExplicitWidth: hasExplicitRichWidth,
          maxWidth: 880.0,
        );
        final innerContentW = hasExplicitOuterW
            ? NodeShapeGeometry.availableInnerWidth(
                shape,
                hasHarness ? math.max(targetW, 212.0) : targetW,
              )
            : targetW;
        final innerW = math.max(88.0, innerContentW - 20.0);
        final aspect = payload?.effectiveImageAspectRatio ?? 1.6;
        final imgH = (innerW / aspect).clamp(80.0, 620.0);
        final noteW = richNoteContainerWidth(
          targetW,
          fixedOuterW: hasExplicitOuterW ? targetW : null,
        );
        final cardH = 36.0 +
            imgH +
            14.0 +
            richFooterHeight(noteW) +
            measureRichNoteExtraHeight(noteW);
        return finishRichCard(
          targetW,
          cardH,
          fixedOuterW: hasExplicitOuterW ? targetW : null,
        );
      }

      if (node.kind == NodeKind.file) {
        final mode = payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard;
        if (mode == FileNodeDisplayMode.badgeCard) {
          final cardW = applyAutoRichFooterWidth(
            (fixedOuterW ?? 258.0).clamp(180.0, 640.0),
            isExplicitWidth: fixedOuterW != null,
            maxWidth: 640.0,
          );
          final noteW = richNoteContainerWidth(
            cardW,
            fixedOuterW: fixedOuterW != null ? cardW : null,
          );
          final cardH = 72.0 +
              richFooterHeight(noteW) +
              measureRichNoteExtraHeight(noteW);
          return finishRichCard(
            cardW,
            cardH,
            fixedOuterW: fixedOuterW != null ? cardW : null,
          );
        }
        final hasExplicitOuterW =
            payload?.displayWidth == null && fixedOuterW != null;
        final targetW = applyAutoRichFooterWidth(
          (payload?.displayWidth ?? fixedOuterW ?? 280.0).clamp(200.0, 720.0),
          isExplicitWidth: hasExplicitRichWidth,
          maxWidth: 720.0,
        );
        final innerContentW = hasExplicitOuterW
            ? NodeShapeGeometry.availableInnerWidth(
                shape,
                hasHarness ? math.max(targetW, 212.0) : targetW,
              )
            : targetW;
        final innerW = math.max(120.0, innerContentW - 20.0);
        final fileName = payload?.fileRef?.name ?? node.title;
        final badge = describeFileType(fileName, payload?.fileRef?.mimeType);
        final aspect = (payload?.previewAspectRatio ?? badge.defaultAspectRatio)
            .clamp(0.55, 2.2);
        final previewH = (innerW / aspect).clamp(140.0, 520.0);
        final noteW = richNoteContainerWidth(
          targetW,
          fixedOuterW: hasExplicitOuterW ? targetW : null,
        );
        final cardH = 38.0 +
            previewH +
            32.0 +
            14.0 +
            richFooterHeight(noteW) +
            measureRichNoteExtraHeight(noteW);
        return finishRichCard(
          targetW,
          cardH,
          fixedOuterW: hasExplicitOuterW ? targetW : null,
        );
      }

      if (node.kind == NodeKind.checklist) {
        final items = payload?.checklistItems ?? const <NodeChecklistItem>[];
        final visibleCount = items.isEmpty ? 0 : math.min(items.length, 6);
        final hasExplicitOuterW =
            payload?.displayWidth == null && fixedOuterW != null;
        final w = applyAutoRichFooterWidth(
          (payload?.displayWidth ?? fixedOuterW ?? 248.0).clamp(196.0, 640.0),
          isExplicitWidth: hasExplicitRichWidth,
          maxWidth: 640.0,
        );
        final noteW = richNoteContainerWidth(
          w,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
        final innerW = math.max(64.0, noteW - 24.0);
        final headerH = math.max(
          24.0,
          _measureText(
            'Ag',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textScaler: textScaler,
          ).height,
        );
        final double listH;
        if (visibleCount == 0) {
          listH = _measureText(
            '点击右上角编辑添加清单项',
            fontSize: 11.5,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            maxWidth: innerW,
            textScaler: textScaler,
          ).height;
        } else {
          final itemTextH = _measureText(
            'Ag',
            fontSize: 12.0,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textScaler: textScaler,
          ).height;
          final itemH = math.max(14.0, itemTextH) + 3.0;
          listH = visibleCount * itemH + (visibleCount - 1) * 4.0;
        }
        final extraMoreH = items.length > 6
            ? 2.0 +
                _measureText(
                  '还有 ${items.length - 6} 项（点击编辑查看全部）',
                  fontSize: 10.5,
                  fontFamily: noteFontFamily,
                  fontFamilyFallback: noteFontFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  maxWidth: innerW,
                  textScaler: textScaler,
                ).height
            : 0.0;
        final h = richCardPadV +
            headerH +
            6.0 +
            listH +
            extraMoreH +
            2.0 +
            richFooterHeight(noteW) +
            measureRichNoteExtraHeight(noteW);
        return finishRichCard(
          w,
          h,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
      }

      if (node.kind == NodeKind.code) {
        final hasExplicitOuterW =
            payload?.displayWidth == null && fixedOuterW != null;
        final w = applyAutoRichFooterWidth(
          (payload?.displayWidth ?? fixedOuterW ?? 276.0).clamp(208.0, 680.0),
          isExplicitWidth: hasExplicitRichWidth,
          maxWidth: 680.0,
        );
        final noteW = richNoteContainerWidth(
          w,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
        final headerH = math.max(
          24.0,
          _measureText(
            'Ag',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textScaler: textScaler,
          ).height,
        );
        final monoLineH = math.max(
          textScaler.scale(11.0) * 1.42,
          _measureText(
            'Ag',
            fontSize: 11.0,
            height: 1.42,
            fontFamily: 'Consolas',
            fontFamilyFallback: const ['JetBrains Mono', 'monospace'],
            textScaler: textScaler,
          ).height,
        );
        final h = richCardPadV +
            headerH +
            6.0 +
            16.0 + // Container(padding: EdgeInsets.all(8))
            (codeLineCount * monoLineH).ceilToDouble() +
            2.0 +
            richFooterHeight(noteW) +
            measureRichNoteExtraHeight(noteW);
        return finishRichCard(
          w,
          h,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
      }

      if (node.kind == NodeKind.link) {
        final hasExplicitOuterW =
            payload?.displayWidth == null && fixedOuterW != null;
        final w = applyAutoRichFooterWidth(
          (payload?.displayWidth ?? fixedOuterW ?? 258.0).clamp(200.0, 640.0),
          isExplicitWidth: hasExplicitRichWidth,
          maxWidth: 640.0,
        );
        final noteW = richNoteContainerWidth(
          w,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
        final headerH = math.max(
          22.0,
          _measureText(
            'Ag',
            fontSize: 11.0,
            fontWeight: FontWeight.w500,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textScaler: textScaler,
          ).height,
        );
        final titleH = _measureText(
          'Ag',
          fontSize: 13.0,
          fontWeight: FontWeight.w600,
          fontFamily: noteFontFamily,
          fontFamilyFallback: noteFontFallback,
          textScaler: textScaler,
        ).height;
        final descH = _measureText(
          'Ag\nAg',
          fontSize: 11.0,
          height: 1.35,
          fontFamily: noteFontFamily,
          fontFamilyFallback: noteFontFallback,
          textScaler: textScaler,
        ).height;
        final h = math.max(
              94.0,
              richCardPadV + headerH + 4.0 + titleH + 3.0 + descH + 2.0,
            ) +
            richFooterHeight(noteW) +
            measureRichNoteExtraHeight(noteW);
        return finishRichCard(
          w,
          h,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
      }

      if (node.kind == NodeKind.metric) {
        final hasBar = payload?.metricProgress != null;
        final hasExplicitOuterW =
            payload?.displayWidth == null && fixedOuterW != null;
        final w = applyAutoRichFooterWidth(
          (payload?.displayWidth ?? fixedOuterW ?? 232.0).clamp(184.0, 560.0),
          isExplicitWidth: hasExplicitRichWidth,
          maxWidth: 560.0,
        );
        final noteW = richNoteContainerWidth(
          w,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
        final headerH = math.max(
          22.0,
          _measureText(
            'Ag',
            fontSize: 12.0,
            fontWeight: FontWeight.w500,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textScaler: textScaler,
          ).height,
        );
        final valueH = _measureText(
          '0123456789',
          fontSize: 22.0,
          fontWeight: FontWeight.w700,
          fontFamily: noteFontFamily,
          fontFamilyFallback: noteFontFallback,
          fontFeatures: const [FontFeature.tabularFigures()],
          textScaler: textScaler,
        ).height;
        final barH = hasBar ? 12.0 : 0.0;
        final h = math.max(
              hasBar ? 92.0 : 78.0,
              richCardPadV + headerH + 6.0 + valueH + barH + 2.0,
            ) +
            richFooterHeight(noteW) +
            measureRichNoteExtraHeight(noteW);
        return finishRichCard(
          w,
          h,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
      }

      if (node.kind == NodeKind.callout) {
        final hasExplicitOuterW =
            payload?.displayWidth == null && fixedOuterW != null;
        final w = applyAutoRichFooterWidth(
          (payload?.displayWidth ?? fixedOuterW ?? 264.0).clamp(200.0, 640.0),
          isExplicitWidth: hasExplicitRichWidth,
          maxWidth: 640.0,
        );
        final noteW = richNoteContainerWidth(
          w,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
        final innerW = math.max(64.0, noteW - 24.0);
        final headerH = math.max(
          24.0,
          _measureText(
            'Ag',
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textScaler: textScaler,
          ).height,
        );
        final trimmedNote = node.note.trim();
        final double bodyH;
        if (trimmedNote.isNotEmpty) {
          final measuredNote = measureNodeMarkdown(
            trimmedNote,
            maxTextWidth: innerW,
            baseFontSize: 11.5,
            baseWeight: FontWeight.w400,
            lineHeight: 1.4,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            textAlign: TextAlign.left,
            textScaler: textScaler,
          );
          bodyH = math.min(measuredNote.height, kNodeInlineNoteMaxHeight);
        } else {
          bodyH = _measureText(
            '点击右上角编辑填写决策依据或风险说明',
            fontSize: 11.5,
            height: 1.4,
            fontFamily: noteFontFamily,
            fontFamilyFallback: noteFontFallback,
            maxWidth: innerW,
            maxLines: 3,
            textScaler: textScaler,
          ).height;
        }
        final h = math.max(
              76.0,
              richCardPadV + headerH + 5.0 + bodyH + 2.0,
            ) +
            richFooterHeight(noteW);
        return finishRichCard(
          w,
          h,
          fixedOuterW: hasExplicitOuterW ? w : null,
        );
      }
    }

    final fontSize = node.style.fontSize ?? (isRoot ? 15.5 : 13.5);
    final variant = NodePalette.resolveVariant(node, isRoot ? 0 : 1);
    final textAlign = NodePalette.resolveTextAlign(node.style.textAlign);
    final fontWeight =
        NodePalette.resolveFontWeight(node.style.fontWeightName, isRoot: isRoot);
    final fontFamily =
        NodePalette.resolveFontFamily(canvasStyle.globalFontFamily);
    final fontFallback =
        NodePalette.resolveFontFallback(canvasStyle.globalFontFamily);

    final baseCardPadChrome = (isRoot ? 28.0 : 22.0) +
        4.4 +
        (variant == NodeCardVariant.accentBar && shape == NodeShape.roundedRect
            ? 4.5
            : 0.0);
    var baseHorizontalChrome = baseCardPadChrome;
    if (node.isTask) baseHorizontalChrome += 25.0;
    if (node.isDeliverable) baseHorizontalChrome += 19.0;
    if (node.style.emoji != null && node.style.emoji!.isNotEmpty) {
      baseHorizontalChrome += textScaler.scale(fontSize) + 9.0;
    }
    if (numberLabel != null && numberLabel.isNotEmpty) {
      baseHorizontalChrome +=
          numberLabel.length * (textScaler.scale(fontSize) * 0.62) + 8.0;
    }

    const widthSafety = 10.0;
    final fixedOuterWidth = node.style.fixedWidth;

    // 椭圆节点展开长备注时使用同心三段式异形备注带排版：
    // 标题居上拱顶，备注贴合内椭圆弧线居中腹，进度与收起按钮居下拱底。
    if (shape == NodeShape.ellipse && showInlineNote) {
      var titleIconChrome = 4.0;
      if (node.isTask) titleIconChrome += 25.0;
      if (node.isDeliverable) titleIconChrome += 19.0;
      if (node.style.emoji != null && node.style.emoji!.isNotEmpty) {
        titleIconChrome += textScaler.scale(fontSize) + 9.0;
      }
      if (numberLabel != null && numberLabel.isNotEmpty) {
        titleIconChrome +=
            numberLabel.length * (textScaler.scale(fontSize) * 0.62) + 8.0;
      }
      const bottomGap = 5.0;
      final capChordRatio = NodeShapeGeometry.ellipseChordRatio(
        NodeShapeGeometry.ellipseBandedCapRatio,
      );

      if (fixedOuterWidth != null) {
        final effRim = math.min(
          NodeShapeGeometry.ellipseBandedRim,
          fixedOuterWidth * 0.08,
        );
        final aIn = math.max(16.0, fixedOuterWidth / 2 - effRim);
        final titleCapW = math.max(48.0, 2.0 * aIn * capChordRatio);
        final footerH = hasFooterMeta
            ? math.max(24.0, footerMeta.heightForWidth(titleCapW))
            : 24.0;
        final wrapFooter = hasFooterMeta && !footerMeta.fitsSingleRow(titleCapW);
        final measuredTitle = measureNodeMarkdown(
          node.title,
          maxTextWidth: math.max(40.0, titleCapW - titleIconChrome - widthSafety),
          baseFontSize: fontSize,
          baseWeight: fontWeight,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
          textAlign: node.style.textAlign == null ? TextAlign.center : textAlign,
          textScaler: textScaler,
        );
        final titleH = math.max(22.0, measuredTitle.height);
        var noteChordRatio = 0.70;
        var outerH = 180.0;
        for (var pass = 0; pass < 2; pass++) {
          final safeNoteW = math.max(
            64.0,
            2.0 * aIn * noteChordRatio -
                NodeShapeGeometry.ellipseNoteFilletSafety,
          );
          final noteTotalH = measureNodeInlineNoteBox(
            node.note,
            maxContainerWidth: safeNoteW,
            fontFamily: fontFamily,
            fontFamilyFallback: fontFallback,
            textScaler: textScaler,
          ).height;
          final stackH = titleH + noteTotalH + bottomGap + footerH;
          outerH = NodeShapeGeometry.ellipseBandedOuterHeight(stackH);
          final m = NodeShapeGeometry.ellipseBandedMetrics(
            width: fixedOuterWidth,
            height: outerH,
          );
          final noteTop = m.capPad + titleH + kNodeInlineNoteTopGap;
          final noteBot = outerH - m.capPad - footerH - bottomGap;
          noteChordRatio = NodeShapeGeometry.ellipseBandNoteChordWidth(
                width: fixedOuterWidth,
                height: outerH,
                noteTop: noteTop,
                noteBottom: noteBot,
              ) /
              (2.0 * m.aIn);
        }
        return (
          size: Size(fixedOuterWidth, outerH + harnessReserve),
          wrapFooterMeta: wrapFooter,
        );
      }

      final footerH = hasFooterMeta
          ? math.max(
              24.0,
              footerMeta.rowHeight + NodeFooterMetaMetrics.topGap + 2.0,
            )
          : 24.0;
      final widthTier = node.style.widthTier ?? NodeWidthTier.standard;
      final minWidth = switch (widthTier) {
        NodeWidthTier.compact => isRoot ? 156.0 : 128.0,
        NodeWidthTier.standard => isRoot ? 188.0 : 156.0,
        NodeWidthTier.wide => isRoot ? 236.0 : 210.0,
      };
      final baseMaxWidth = switch (widthTier) {
        NodeWidthTier.compact => isRoot ? 230.0 : 210.0,
        NodeWidthTier.standard => isRoot ? 310.0 : 276.0,
        NodeWidthTier.wide => isRoot ? 400.0 : 370.0,
      };
      final maxWidth = math.max(baseMaxWidth, 320.0);
      final probeNoteW = math.max(64.0, maxWidth - 28.0);
      final noteProbe = measureNodeInlineNoteBox(
        node.note,
        maxContainerWidth: probeNoteW,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        textScaler: textScaler,
      );
      final desiredNoteW = (noteProbe.width + 4.0)
          .clamp(
            math.min(
              probeNoteW,
              math.max(minWidth - 24.0, kNodeInlineNoteMinExpandedWidth),
            ),
            probeNoteW,
          )
          .toDouble();
      final noteTotalH = desiredNoteW == probeNoteW
          ? noteProbe.height
          : measureNodeInlineNoteBox(
              node.note,
              maxContainerWidth: desiredNoteW,
              fontFamily: fontFamily,
              fontFamilyFallback: fontFallback,
              textScaler: textScaler,
            ).height;
      final measuredTitle = measureNodeMarkdown(
        node.title,
        maxTextWidth:
            math.max(50.0, (desiredNoteW / 0.72) * capChordRatio - titleIconChrome),
        baseFontSize: fontSize,
        baseWeight: fontWeight,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        textAlign: node.style.textAlign == null ? TextAlign.center : textAlign,
        textScaler: textScaler,
      );
      final titleH = math.max(22.0, measuredTitle.height);
      final stackH = titleH + noteTotalH + bottomGap + footerH;
      final outerH = NodeShapeGeometry.ellipseBandedOuterHeight(stackH);
      final m = NodeShapeGeometry.ellipseBandedMetrics(
        width: 300.0,
        height: outerH,
      );
      final noteTop = m.capPad + titleH + kNodeInlineNoteTopGap;
      final noteBot = outerH - m.capPad - footerH - bottomGap;
      final dyTop = (noteTop - outerH / 2) / m.bIn;
      final dyBot = (noteBot - outerH / 2) / m.bIn;
      final noteChordRatio = math.min(
        NodeShapeGeometry.ellipseChordRatio(dyTop),
        NodeShapeGeometry.ellipseChordRatio(dyBot),
      );
      final outerWForNote =
          (desiredNoteW + NodeShapeGeometry.ellipseNoteFilletSafety) /
                  noteChordRatio +
              NodeShapeGeometry.ellipseBandedRim * 2;
      final outerWForTitle =
          (measuredTitle.width + titleIconChrome + widthSafety) /
                  capChordRatio +
              NodeShapeGeometry.ellipseBandedRim * 2;
      final outerWForFooter = hasFooterMeta
          ? (footerMeta.singleRowWidth + 4.0) / capChordRatio +
              NodeShapeGeometry.ellipseBandedRim * 2
          : 0.0;
      final outerW = math.max(
        math.max(math.max(outerWForNote, outerWForTitle), outerWForFooter),
        hasHarness ? 212.0 : 180.0,
      );
      return (
        size: Size(outerW, outerH + harnessReserve),
        wrapFooterMeta: false,
      );
    }

    if (fixedOuterWidth != null) {
      final innerWidth =
          NodeShapeGeometry.availableInnerWidth(shape, fixedOuterWidth);
      final effectiveMaxTextW =
          math.max(50.0, innerWidth - baseHorizontalChrome - widthSafety);
      final measured = measureNodeMarkdown(
        node.title,
        maxTextWidth: effectiveMaxTextW,
        baseFontSize: fontSize,
        baseWeight: fontWeight,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        textAlign: textAlign,
        textScaler: textScaler,
      );
      final noteExtraHeight = showInlineNote
          ? measureNodeInlineNoteBox(
              node.note,
              maxContainerWidth:
                  math.max(64.0, innerWidth - baseCardPadChrome),
              fontFamily: fontFamily,
              fontFamilyFallback: fontFallback,
              textScaler: textScaler,
            ).height
          : 0.0;
      final footerInnerW = math.max(48.0, innerWidth - baseCardPadChrome - 4.0);
      final footerMetaH = hasFooterMeta
          ? math.max(24.0, footerMeta.heightForWidth(footerInnerW))
          : 0.0;
      final baseVerticalChrome =
          (hasFooterMeta ? 12.0 + 4.4 + footerMetaH : 16.0 + 4.4) +
              noteExtraHeight;
      final minInnerCardHeight =
          (isRoot ? 52.0 : 44.0) + footerMetaH + noteExtraHeight;
      final innerHeight =
          math.max(minInnerCardHeight, measured.height + baseVerticalChrome);
      final outerHeight = NodeShapeGeometry.expandHeight(shape, innerHeight);
      return (
        size: Size(fixedOuterWidth, outerHeight + harnessReserve),
        wrapFooterMeta: hasFooterMeta && !footerMeta.fitsSingleRow(footerInnerW),
      );
    }

    final widthTier = node.style.widthTier ?? NodeWidthTier.standard;
    final minWidth = switch (widthTier) {
      NodeWidthTier.compact => isRoot ? 156.0 : 128.0,
      NodeWidthTier.standard => isRoot ? 188.0 : 156.0,
      NodeWidthTier.wide => isRoot ? 236.0 : 210.0,
    };
    final baseMaxWidth = switch (widthTier) {
      NodeWidthTier.compact => isRoot ? 230.0 : 210.0,
      NodeWidthTier.standard => isRoot ? 310.0 : 276.0,
      NodeWidthTier.wide => isRoot ? 400.0 : 370.0,
    };
    final maxWidth =
        showInlineNote ? math.max(baseMaxWidth, 320.0) : baseMaxWidth;

    final effectiveMaxTextW =
        math.max(50.0, maxWidth - baseHorizontalChrome - widthSafety);
    final measured = measureNodeMarkdown(
      node.title,
      maxTextWidth: effectiveMaxTextW,
      baseFontSize: fontSize,
      baseWeight: fontWeight,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      textAlign: textAlign,
      textScaler: textScaler,
    );

    final effectiveMinWidth = hasHarness ? math.max(minWidth, 212.0) : minWidth;
    var innerWidth = (measured.width + baseHorizontalChrome + widthSafety)
        .clamp(effectiveMinWidth, maxWidth);

    if (hasFooterMeta) {
      final footerDesiredCardW =
          footerMeta.singleRowWidth + baseCardPadChrome + 4.0;
      innerWidth = math.max(innerWidth, math.min(footerDesiredCardW, 480.0));
    }

    var noteExtraHeight = 0.0;
    if (showInlineNote) {
      final probeNoteW = math.max(64.0, maxWidth - baseCardPadChrome);
      final noteProbe = measureNodeInlineNoteBox(
        node.note,
        maxContainerWidth: probeNoteW,
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        textScaler: textScaler,
      );
      final desiredNoteCardW = (noteProbe.width + baseCardPadChrome + 4.0)
          .clamp(
            math.min(
              maxWidth,
              math.max(effectiveMinWidth, kNodeInlineNoteMinExpandedWidth),
            ),
            maxWidth,
          )
          .toDouble();
      innerWidth = math.max(innerWidth, desiredNoteCardW);
      final finalNoteW = math.max(64.0, innerWidth - baseCardPadChrome);
      noteExtraHeight = finalNoteW == probeNoteW
          ? noteProbe.height
          : measureNodeInlineNoteBox(
              node.note,
              maxContainerWidth: finalNoteW,
              fontFamily: fontFamily,
              fontFamilyFallback: fontFallback,
              textScaler: textScaler,
            ).height;
    }

    final footerInnerW = math.max(48.0, innerWidth - baseCardPadChrome - 4.0);
    final footerMetaH = hasFooterMeta
        ? math.max(24.0, footerMeta.heightForWidth(footerInnerW))
        : 0.0;

    final baseVerticalChrome =
        (hasFooterMeta ? 12.0 + 4.4 + footerMetaH : 16.0 + 4.4) +
            noteExtraHeight;
    final minInnerCardHeight =
        (isRoot ? 52.0 : 44.0) + footerMetaH + noteExtraHeight;
    final innerHeight =
        math.max(minInnerCardHeight, measured.height + baseVerticalChrome);
    final expanded = NodeShapeGeometry.expandSize(
      shape,
      innerWidth: innerWidth,
      innerHeight: innerHeight,
    );
    final outerWidth =
        hasHarness ? math.max(expanded.width, 212.0) : expanded.width;
    final totalHeight = expanded.height + harnessReserve;

    return (
      size: Size(outerWidth, totalHeight),
      wrapFooterMeta: hasFooterMeta && !footerMeta.fitsSingleRow(footerInnerW),
    );
  }
}

class _FooterMetaCacheKey {
  const _FooterMetaCacheKey({
    required this.taskLabel,
    required this.hasNote,
    required this.attachmentCount,
    required this.customPropCount,
    required this.dueLabel,
    required this.textScaler,
    required this.fontFamily,
  });

  final String taskLabel;
  final bool hasNote;
  final int attachmentCount;
  final int customPropCount;
  final String dueLabel;
  final TextScaler textScaler;
  final String? fontFamily;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _FooterMetaCacheKey &&
          taskLabel == other.taskLabel &&
          hasNote == other.hasNote &&
          attachmentCount == other.attachmentCount &&
          customPropCount == other.customPropCount &&
          dueLabel == other.dueLabel &&
          textScaler == other.textScaler &&
          fontFamily == other.fontFamily;

  @override
  int get hashCode => Object.hash(
        taskLabel,
        hasNote,
        attachmentCount,
        customPropCount,
        dueLabel,
        textScaler,
        fontFamily,
      );
}

/// 节点底部元信息行（任务进度、备注按钮、附件、自定义属性、截止日期）的精确测量结果。
class NodeFooterMetaMetrics {
  const NodeFooterMetaMetrics({
    required this.itemWidths,
    required this.singleRowWidth,
    required this.rowHeight,
  });

  static const NodeFooterMetaMetrics empty = NodeFooterMetaMetrics(
    itemWidths: <double>[],
    singleRowWidth: 0.0,
    rowHeight: 0.0,
  );

  static const double wrapSpacing = 6.0;
  static const double wrapRunSpacing = 4.0;
  static const double topGap = 5.0;

  final List<double> itemWidths;
  final double singleRowWidth;
  final double rowHeight;

  bool get isEmpty => itemWidths.isEmpty;

  bool fitsSingleRow(double innerWidth) =>
      isEmpty || singleRowWidth <= innerWidth + 0.01;

  /// 计算给定内容宽度下底部元信息区所需的总垂直高度（含顶部 5px 间距）。
  double heightForWidth(double innerWidth) {
    if (isEmpty) return 0.0;
    if (fitsSingleRow(innerWidth)) {
      return topGap + rowHeight + 2.0;
    }
    final safeW = math.max(1.0, innerWidth);
    var lines = 1;
    var cursorX = 0.0;
    for (final w in itemWidths) {
      if (cursorX > 0.0 && cursorX + wrapSpacing + w > safeW) {
        lines++;
        cursorX = w;
      } else {
        cursorX = cursorX == 0.0 ? w : cursorX + wrapSpacing + w;
      }
    }
    return topGap + lines * rowHeight + (lines - 1) * wrapRunSpacing + 2.0;
  }
}

class _NodeSizeCacheKey {
  const _NodeSizeCacheKey({
    required this.title,
    required this.note,
    required this.hasNote,
    required this.showInlineNote,
    required this.hasHarness,
    required this.hasFooterMeta,
    required this.taskProgressLabel,
    required this.attachmentCount,
    required this.customPropCount,
    required this.dueDateLabel,
    required this.isRoot,
    required this.globalFontFamily,
    required this.showAllNotes,
    required this.numberLabel,
    required this.textScaler,
    required this.kind,
    required this.isContentCollapsed,
    required this.isTask,
    required this.isDeliverable,
    required this.variant,
    required this.shape,
    required this.emoji,
    required this.fontSize,
    required this.widthTier,
    required this.fixedWidth,
    required this.fontWeightName,
    required this.textAlign,
    required this.payloadDisplayWidth,
    required this.imageAspect,
    required this.fileDisplayMode,
    required this.fileName,
    required this.fileMime,
    required this.previewAspectRatio,
    required this.checklistCount,
    required this.codeLineCount,
    required this.metricHasBar,
  });

  final String title;
  final String note;
  final bool hasNote;
  final bool showInlineNote;
  final bool hasHarness;
  final bool hasFooterMeta;
  final String taskProgressLabel;
  final int attachmentCount;
  final int customPropCount;
  final String dueDateLabel;
  final bool isRoot;
  final String globalFontFamily;
  final bool showAllNotes;
  final String? numberLabel;
  final TextScaler textScaler;
  final NodeKind kind;
  final bool isContentCollapsed;
  final bool isTask;
  final bool isDeliverable;
  final NodeCardVariant? variant;
  final NodeShape? shape;
  final String? emoji;
  final double? fontSize;
  final NodeWidthTier? widthTier;
  final double? fixedWidth;
  final String? fontWeightName;
  final NodeTextAlign? textAlign;
  final double? payloadDisplayWidth;
  final double imageAspect;
  final FileNodeDisplayMode? fileDisplayMode;
  final String? fileName;
  final String? fileMime;
  final double? previewAspectRatio;
  final int checklistCount;
  final int codeLineCount;
  final bool metricHasBar;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _NodeSizeCacheKey &&
          title == other.title &&
          note == other.note &&
          hasNote == other.hasNote &&
          showInlineNote == other.showInlineNote &&
          hasHarness == other.hasHarness &&
          hasFooterMeta == other.hasFooterMeta &&
          taskProgressLabel == other.taskProgressLabel &&
          attachmentCount == other.attachmentCount &&
          customPropCount == other.customPropCount &&
          dueDateLabel == other.dueDateLabel &&
          isRoot == other.isRoot &&
          globalFontFamily == other.globalFontFamily &&
          showAllNotes == other.showAllNotes &&
          numberLabel == other.numberLabel &&
          textScaler == other.textScaler &&
          kind == other.kind &&
          isContentCollapsed == other.isContentCollapsed &&
          isTask == other.isTask &&
          isDeliverable == other.isDeliverable &&
          variant == other.variant &&
          shape == other.shape &&
          emoji == other.emoji &&
          fontSize == other.fontSize &&
          widthTier == other.widthTier &&
          fixedWidth == other.fixedWidth &&
          fontWeightName == other.fontWeightName &&
          textAlign == other.textAlign &&
          payloadDisplayWidth == other.payloadDisplayWidth &&
          imageAspect == other.imageAspect &&
          fileDisplayMode == other.fileDisplayMode &&
          fileName == other.fileName &&
          fileMime == other.fileMime &&
          previewAspectRatio == other.previewAspectRatio &&
          checklistCount == other.checklistCount &&
          codeLineCount == other.codeLineCount &&
          metricHasBar == other.metricHasBar;

  @override
  int get hashCode => Object.hashAll(<Object?>[
        title,
        note,
        hasNote,
        showInlineNote,
        hasHarness,
        hasFooterMeta,
        taskProgressLabel,
        attachmentCount,
        customPropCount,
        dueDateLabel,
        isRoot,
        globalFontFamily,
        showAllNotes,
        numberLabel,
        textScaler,
        kind,
        isContentCollapsed,
        isTask,
        isDeliverable,
        variant,
        shape,
        emoji,
        fontSize,
        widthTier,
        fixedWidth,
        fontWeightName,
        textAlign,
        payloadDisplayWidth,
        imageAspect,
        fileDisplayMode,
        fileName,
        fileMime,
        previewAspectRatio,
        checklistCount,
        codeLineCount,
        metricHasBar,
      ]);
}
