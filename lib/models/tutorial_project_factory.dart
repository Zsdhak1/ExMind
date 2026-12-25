import 'dart:ui';

import 'mind_map_project.dart';
import 'mind_node.dart';

/// 实例教学示例思维导图工厂。
///
/// 使用全部固定且稳定的节点 ID，确保交互式实战演练的目标定位、画布聚焦与
/// 自动完成检测在任何端与会话重启后都 100% 稳定可靠。
abstract final class TutorialProjectFactory {
  static const String tutorialProjectId = 'proj_exmind_tutorial';
  static const String tutorialProjectName = 'ExMind 上手示例';

  static const String rootNodeId = 'tut_root';

  // 分支一：核心编辑与结构（右侧）
  static const String branchCoreId = 'tut_branch_core';
  static const String nodeAddId = 'tut_node_add';
  static const String nodeEditId = 'tut_node_edit';
  static const String nodeTaskId = 'tut_node_task';
  static const String nodeFoldId = 'tut_node_fold';
  static const String foldChildAId = 'tut_fold_c1';
  static const String foldChildBId = 'tut_fold_c2';

  // 分支二：视觉样式与自由整理（右侧）
  static const String branchStyleId = 'tut_branch_style';
  static const String nodeStyleId = 'tut_node_style';
  static const String nodeNoteId = 'tut_node_note';

  // 独立自由练习节点（支持连线手柄 / Alt+L 连接到任意分支）
  static const String freeOrphanId = 'tut_free_orphan';

  // 分支三：按需探索的进阶能力（左侧）
  static const String branchAdvancedId = 'tut_branch_advanced';
  static const String advHomeId = 'tut_adv_home';
  static const String advDeliverableId = 'tut_adv_deliverable';
  static const String advAiId = 'tut_adv_ai';

  static const String initialEditNodeTitle = '编辑节点标题';
  static const Offset freeOrphanInitialOffset = Offset(260, 220);

  /// 构建一份全新的「ExMind 上手示例」教学导图项目。
  static MindMapProject create({DateTime? now}) {
    final ts = (now ?? DateTime.now()).toUtc();
    final nodes = <String, MindNode>{
      rootNodeId: MindNode(
        id: rootNodeId,
        title: tutorialProjectName,
        childrenIds: const <String>[
          branchCoreId,
          branchStyleId,
          branchAdvancedId,
          freeOrphanId,
        ],
        note: '专用于操作练习的示例导图，修改后可随时在右下角清单中还原。',
        createdAt: ts,
        updatedAt: ts,
      ),

      // ── 分支一：核心编辑（右侧）──
      branchCoreId: MindNode(
        id: branchCoreId,
        parentId: rootNodeId,
        branchSide: 1,
        title: '核心编辑',
        childrenIds: const <String>[
          nodeAddId,
          nodeEditId,
          nodeTaskId,
          nodeFoldId,
        ],
        createdAt: ts,
        updatedAt: ts,
      ),
      nodeAddId: MindNode(
        id: nodeAddId,
        parentId: branchCoreId,
        title: '新建子节点',
        note: '选中本节点后按 Tab，或点击顶部工具栏「+」创建子节点。',
        createdAt: ts,
        updatedAt: ts,
      ),
      nodeEditId: MindNode(
        id: nodeEditId,
        parentId: branchCoreId,
        title: initialEditNodeTitle,
        note: '双击或按 F2 进入编辑，Enter 提交，Ctrl+Enter 节点内换行。',
        createdAt: ts,
        updatedAt: ts,
      ),
      nodeTaskId: MindNode(
        id: nodeTaskId,
        parentId: branchCoreId,
        title: '勾选完成任务',
        isTask: true,
        isDone: false,
        createdAt: ts,
        updatedAt: ts,
      ),
      nodeFoldId: MindNode(
        id: nodeFoldId,
        parentId: branchCoreId,
        title: '折叠与展开分支',
        childrenIds: const <String>[foldChildAId, foldChildBId],
        createdAt: ts,
        updatedAt: ts,
      ),
      foldChildAId: MindNode(
        id: foldChildAId,
        parentId: nodeFoldId,
        title: '分支项 A',
        createdAt: ts,
        updatedAt: ts,
      ),
      foldChildBId: MindNode(
        id: foldChildBId,
        parentId: nodeFoldId,
        title: '分支项 B',
        createdAt: ts,
        updatedAt: ts,
      ),

      // ── 分支二：样式与整理（右侧）──
      branchStyleId: MindNode(
        id: branchStyleId,
        parentId: rootNodeId,
        branchSide: 1,
        title: '样式与整理',
        childrenIds: const <String>[nodeStyleId, nodeNoteId],
        createdAt: ts,
        updatedAt: ts,
      ),
      nodeStyleId: MindNode(
        id: nodeStyleId,
        parentId: branchStyleId,
        title: '调整样式与形状',
        note: '选中后通过上方快捷条改色、换形或加粗，也可在右侧面板细调。',
        createdAt: ts,
        updatedAt: ts,
      ),
      nodeNoteId: MindNode(
        id: nodeNoteId,
        parentId: branchStyleId,
        title: '备注与附件',
        note: '右侧详情页支持长文本备注、自定义属性、本地图片与文件附件。',
        createdAt: ts,
        updatedAt: ts,
      ),

      // ── 独立自由练习节点（与 MindMapController.addFloatingNodeAt 存储结构完全一致）──
      freeOrphanId: MindNode(
        id: freeOrphanId,
        parentId: rootNodeId,
        title: '独立自由节点',
        note: '选中后拖动左侧连线手柄，或按 Alt+L 挂载到任意分支。',
        freePosition: freeOrphanInitialOffset,
        style: const NodeStyle(edgeStyle: EdgeStyle.none),
        createdAt: ts,
        updatedAt: ts,
      ),

      // ── 分支三：进阶功能（左侧）──
      branchAdvancedId: MindNode(
        id: branchAdvancedId,
        parentId: rootNodeId,
        branchSide: -1,
        title: '进阶功能',
        childrenIds: const <String>[advHomeId, advDeliverableId, advAiId],
        createdAt: ts,
        updatedAt: ts,
      ),
      advHomeId: MindNode(
        id: advHomeId,
        parentId: branchAdvancedId,
        title: '项目主页与回收站',
        createdAt: ts,
        updatedAt: ts,
      ),
      advDeliverableId: MindNode(
        id: advDeliverableId,
        parentId: branchAdvancedId,
        title: '核心交付物与 STAR 总结',
        isDeliverable: true,
        createdAt: ts,
        updatedAt: ts,
      ),
      advAiId: MindNode(
        id: advAiId,
        parentId: branchAdvancedId,
        title: 'AI 拆解与本地 MCP',
        createdAt: ts,
        updatedAt: ts,
      ),
    };

    return MindMapProject(
      id: tutorialProjectId,
      name: tutorialProjectName,
      rootNodeId: rootNodeId,
      canvasStyle: const CanvasStyle(
        structure: MapStructure.mindMap,
        rainbowBranch: true,
        colorSchemeId: 'colorful',
      ),
      nodes: nodes,
      createdAt: ts,
      updatedAt: ts,
    );
  }
}
