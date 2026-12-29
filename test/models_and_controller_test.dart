import 'dart:async';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class InMemoryStorageRepository implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};
  Future<void> Function(MindMapProject project)? onBeforeSaveProject;
  final List<String> savedProjectTitles = <String>[];

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<void> saveIndex(ProjectIndex index) async {
    _index = index;
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveProject(MindMapProject project) async {
    final hook = onBeforeSaveProject;
    if (hook != null) {
      await hook(project);
    }
    _projects[project.id] = project;
    savedProjectTitles.add(project.nodes[project.rootNodeId]?.title ?? '');
  }

  @override
  Future<void> deleteProject(String projectId) async {
    _projects.remove(projectId);
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {
    _chats[history.nodeId] = history;
  }

  @override
  Future<void> deleteNodeChat(String chatKey) async {
    _chats.remove(chatKey);
  }

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    final prefix = '${projectId}__';
    _chats.removeWhere(
      (key, _) =>
          key.startsWith(prefix) ||
          (key != 'root' && nodeIds.contains(key)),
    );
  }


  final Map<String, SavedDeliverableReport> _reports =
      <String, SavedDeliverableReport>{};

  @override
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final list = _reports.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    _reports[report.id] = report;
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    _reports.remove(reportId);
  }

  @override
  Future<String> getStorageDescription() async => '内存测试存储';
}

void main() {
  group('数据模型 JSON 往返测试', () {
    test('MindMapProject 完整保留核心字段与阶段二/三预留槽位', () {
      final now = DateTime.utc(2026, 12, 23, 10, 0);
      final node = MindNode(
        id: 'n1',
        parentId: 'root',
        title: '接入 MCP 服务',
        isTask: true,
        isDone: true,
        dueDate: '2026-12-31',
        note: '使用 Streamable HTTP',
        freePosition: const Offset(42, -18),
        createdAt: now,
        updatedAt: now,
        style: const NodeStyle(
          variant: NodeCardVariant.softFill,
          accentColorHex: '#3B82F6',
          emoji: '🚀',
          widthTier: NodeWidthTier.wide,
          edgeStyle: EdgeStyle.dashed,
        ),
        isDeliverable: true,
        customProps: const {'奖项': '一等奖', '指标': '99.5%'},
        attachments: const [
          AttachmentRef(
            id: 'att1',
            name: 'design.pdf',
            localPath: r'C:\docs\design.pdf',
            webFallbackUrl: 'https://example.com/design.pdf',
          ),
        ],
        harness: HarnessBinding(
          harnessName: 'Codex CLI',
          sessionId: 'sess_01',
          status: 'running',
          todos: const [
            HarnessTodoItem(id: 't1', title: '编写接口', isDone: true),
            HarnessTodoItem(id: 't2', title: '补充测试', isDone: false),
          ],
          updatedAt: now,
        ),
      );
      final root = MindNode(
        id: 'root',
        title: '测试项目',
        childrenIds: const ['n1'],
        createdAt: now,
        updatedAt: now,
      );
      final project = MindMapProject(
        id: 'p1',
        name: '测试项目',
        rootNodeId: 'root',
        layoutMode: LayoutMode.free,
        nodes: {'root': root, 'n1': node},
        customProps: const {'分类': '自用'},
        createdAt: now,
        updatedAt: now,
      );

      final roundTrip = MindMapProject.fromJson(project.toJson());
      expect(roundTrip.id, 'p1');
      expect(roundTrip.layoutMode, LayoutMode.free);
      expect(roundTrip.customProps['分类'], '自用');

      final restored = roundTrip.nodes['n1']!;
      expect(restored.title, '接入 MCP 服务');
      expect(restored.isTask, true);
      expect(restored.isDone, true);
      expect(restored.dueDate, '2026-12-31');
      expect(restored.freePosition, const Offset(42, -18));
      expect(restored.isFreePositioned, true);
      expect(restored.style.variant, NodeCardVariant.softFill);
      expect(restored.style.edgeStyle, EdgeStyle.dashed);
      expect(restored.isDeliverable, true);
      expect(restored.customProps['奖项'], '一等奖');
      expect(restored.attachments.single.webFallbackUrl,
          'https://example.com/design.pdf');
      expect(restored.harness?.harnessName, 'Codex CLI');
      expect(restored.harness?.todos.length, 2);
    });
    test('旧版 JSON 中的 freeOffset 字段可向后兼容解析为 freePosition', () {
      final legacyNode = MindNode.fromJson(<String, dynamic>{
        'id': 'legacy_1',
        'parentId': 'root',
        'title': '旧节点',
        'freeOffset': <String, double>{'dx': 100, 'dy': 50},
      });
      expect(legacyNode.freePosition, const Offset(100, 50));
      expect(legacyNode.isFreePositioned, true);
    });
  });

  group('MindMapController 核心业务逻辑测试', () {
    late MindMapController controller;

    setUp(() async {
      controller = MindMapController(storage: InMemoryStorageRepository());
      await controller.initialize();
    });

    tearDown(() => controller.dispose());

    test('初始化生成示例导图并正确递归汇总子任务进度 (2/4)', () {
      expect(controller.activeProject, isNotNull);
      final stage1Progress = controller.computeTaskProgress('stage_1');
      expect(stage1Progress.done, 2);
      expect(stage1Progress.total, 4);

      final rootProgress = controller.computeTaskProgress('root');
      expect(rootProgress.done, 2);
      expect(rootProgress.total, 10);
    });

    test('新增子节点、同级节点、复制子树与删除子树', () {
      final childId = controller.addChildNode('stage_1', startEdit: false)!;
      expect(
        controller.activeProject!.nodes['stage_1']!.childrenIds.last,
        childId,
      );

      final siblingId = controller.addSiblingNode(childId, startEdit: false)!;
      final childrenAfterSibling =
          controller.activeProject!.nodes['stage_1']!.childrenIds;
      expect(
        childrenAfterSibling.indexOf(siblingId),
        childrenAfterSibling.indexOf(childId) + 1,
      );

      controller.selectNode('stage_2');
      final clonedId = controller.duplicateSelectedNodes().single;
      expect(clonedId, isNot('stage_2'));
      expect(
        controller.activeProject!.nodes[clonedId]!.childrenIds.length,
        controller.activeProject!.nodes['stage_2']!.childrenIds.length,
      );
      // 副本中的子节点 ID 必须是全新生成的
      expect(
        controller.activeProject!.nodes[clonedId]!.childrenIds.toSet()
            .intersection(
              controller.activeProject!.nodes['stage_2']!.childrenIds.toSet(),
            ),
        isEmpty,
      );

      expect(controller.deleteNode('root'), false);
      expect(controller.deleteNode(clonedId), true);
      expect(controller.activeProject!.nodes.containsKey(clonedId), false);
    });

    test('自动排版拖拽防循环嵌套、支持上下排序与变更父节点', () {
      // 不能把自己拖进自己的子节点
      expect(controller.moveNode('stage_1', 's1_t1', DropZone.inside), false);

      // 将 stage_3 拖到 stage_1 上方
      expect(controller.moveNode('stage_3', 'stage_1', DropZone.above), true);
      expect(
        controller.activeProject!.nodes['root']!.childrenIds.first,
        'stage_3',
      );

      // 将 s1_t1 拖入 stage_2 中间变更父节点
      expect(controller.moveNode('s1_t1', 'stage_2', DropZone.inside), true);
      expect(controller.activeProject!.nodes['s1_t1']!.parentId, 'stage_2');
      expect(
        controller.activeProject!.nodes['stage_2']!.childrenIds.contains('s1_t1'),
        true,
      );
      expect(
        controller.activeProject!.nodes['stage_1']!.childrenIds.contains('s1_t1'),
        false,
      );
    });

    test('自由拖动仅锁定实际拖动过的节点，切换工具模式不弹回且不污染撤销栈', () {
      controller.setLayoutMode(LayoutMode.free);
      expect(controller.canUndo, false);

      // 小于 3px 的抖动点击不应把节点标记为自由定位
      controller.beginFreeDrag('stage_1', const Offset(200, 100));
      controller.updateFreePositionLive('stage_1', const Offset(1.5, 1.0));
      controller.endFreeDrag();
      expect(
        controller.activeProject!.nodes['stage_1']!.isFreePositioned,
        false,
      );
      expect(controller.canUndo, false);

      // 超过阈值的真实拖动只锁定 stage_1
      controller.beginFreeDrag('stage_1', const Offset(200, 100));
      controller.updateFreePositionLive('stage_1', const Offset(10, 20));
      controller.updateFreePositionLive('stage_1', const Offset(15, -5));
      controller.endFreeDrag();

      expect(
        controller.activeProject!.nodes['stage_1']!.freePosition,
        const Offset(225, 115),
      );
      expect(
        controller.activeProject!.nodes['stage_2']!.isFreePositioned,
        false,
      );
      expect(controller.hasAnyFreePositionedNodes, true);

      // 切回自动排版工具模式，自由定位的 stage_1 必须留在原地且不新增撤销步
      controller.setLayoutMode(LayoutMode.auto);
      expect(
        controller.activeProject!.nodes['stage_1']!.freePosition,
        const Offset(225, 115),
      );

      // 一次撤销应回到拖动前状态（自动排版）
      controller.undo();
      expect(
        controller.activeProject!.nodes['stage_1']!.isFreePositioned,
        false,
      );

      controller.redo();
      expect(
        controller.activeProject!.nodes['stage_1']!.freePosition,
        const Offset(225, 115),
      );

      // 在自动排版模式下拖动自由节点归队，仅该节点恢复自动排版
      controller.beginFreeDrag('stage_2', const Offset(200, 300));
      controller.updateFreePositionLive('stage_2', const Offset(40, 20));
      controller.endFreeDrag();
      expect(controller.moveNode('stage_1', 'stage_3', DropZone.above), true);
      expect(
        controller.activeProject!.nodes['stage_1']!.isFreePositioned,
        false,
      );
      expect(
        controller.activeProject!.nodes['stage_2']!.isFreePositioned,
        true,
      );

      // 右键单个恢复自动排版
      controller.resetNodeToAutoLayout('stage_2');
      expect(controller.hasAnyFreePositionedNodes, false);

      // 再次自由拖动并用全部归位清除
      controller.beginFreeDrag('stage_1', const Offset(200, 100));
      controller.updateFreePositionLive('stage_1', const Offset(30, 30));
      controller.endFreeDrag();
      controller.resetFreePositions();
      expect(controller.hasAnyFreePositionedNodes, false);
    });

    test('多步撤销重做与任务状态切换', () {
      controller.toggleDone('s1_t3');
      expect(controller.computeTaskProgress('stage_1').done, 3);

      controller.toggleTask('s1_t3');
      expect(controller.computeTaskProgress('stage_1').total, 3);

      controller.undo();
      expect(controller.computeTaskProgress('stage_1').total, 4);
      expect(controller.computeTaskProgress('stage_1').done, 3);

      controller.undo();
      expect(controller.computeTaskProgress('stage_1').done, 2);

      controller.redo();
      expect(controller.computeTaskProgress('stage_1').done, 3);
    });

    test('moveNode 拖回原本位置不产生空撤销记录', () {
      expect(controller.canUndo, false);
      expect(controller.moveNode('stage_1', 'stage_2', DropZone.above), false);
      expect(controller.moveNode('stage_3', 'root', DropZone.inside), false);
      expect(controller.canUndo, false);
    });

    test('写盘期间新产生的编辑不会被吞掉，保存失败后会亮错并支持重试', () async {
      final storage = InMemoryStorageRepository();
      final ctrl = MindMapController(storage: storage);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final firstSaveStarted = Completer<void>();
      final releaseFirstSave = Completer<void>();
      var saveCall = 0;

      storage.onBeforeSaveProject = (_) async {
        saveCall += 1;
        if (saveCall == 1) {
          firstSaveStarted.complete();
          await releaseFirstSave.future;
        }
      };

      ctrl.renameNode('root', '第一次修改');
      final flushFuture = ctrl.flushSave();
      await firstSaveStarted.future;

      // 在第一次写盘尚未完成时继续修改
      ctrl.renameNode('root', '第二次修改');
      releaseFirstSave.complete();
      await flushFuture;

      expect(saveCall, 2);
      expect(storage.savedProjectTitles.last, '第二次修改');
      expect(ctrl.lastSaveError, isNull);

      // 模拟写盘报错后可重试成功
      storage.onBeforeSaveProject = (_) async {
        throw StateError('磁盘已满');
      };
      ctrl.renameNode('root', '第三次修改');
      await ctrl.flushSave();
      expect(ctrl.lastSaveError, contains('磁盘已满'));

      storage.onBeforeSaveProject = null;
      await ctrl.flushSave();
      expect(ctrl.lastSaveError, isNull);
      expect(storage.savedProjectTitles.last, '第三次修改');
    });

    test('同级重排、上方插入同级、插入父节点、自由主题与全选/一键折叠展开', () {
      // 1. Alt+上移：stage_2 上移到 stage_1 之前
      expect(controller.reorderNode('stage_2', -1), true);
      expect(
        controller.activeProject!.rootNode!.childrenIds.indexOf('stage_2'),
        0,
      );

      // 2. Shift+Enter 在上方插入同级
      final aboveId = controller.addSiblingNode(
        'stage_1',
        insertBefore: true,
        startEdit: false,
      );
      expect(aboveId, isNotNull);
      final rootChildren = controller.activeProject!.rootNode!.childrenIds;
      expect(rootChildren.indexOf(aboveId!), rootChildren.indexOf('stage_1') - 1);

      // 3. Shift+Tab 将多个同级节点包裹到新父节点下
      controller.setSelectedNodes({'s1_t1', 's1_t2'}, primaryId: 's1_t1');
      final wrapperId = controller.insertParentNode('s1_t1', startEdit: false);
      expect(wrapperId, isNotNull);
      final wrapper = controller.activeProject!.nodes[wrapperId!]!;
      expect(wrapper.childrenIds, ['s1_t1', 's1_t2']);
      expect(controller.activeProject!.nodes['s1_t1']!.parentId, wrapperId);
      expect(controller.activeProject!.nodes['s1_t2']!.parentId, wrapperId);

      // 4. 空白画布创建独立自由主题（EdgeStyle.none），拖入树中后自动恢复连线
      final floatId = controller.addFloatingNodeAt(
        const Offset(360, -180),
        title: '灵感便签',
        startEdit: false,
      );
      expect(floatId, isNotNull);
      final floatNode = controller.activeProject!.nodes[floatId!]!;
      expect(floatNode.isFreePositioned, true);
      expect(floatNode.style.edgeStyle, EdgeStyle.none);

      expect(controller.moveNode(floatId, 'stage_2', DropZone.inside), true);
      final attached = controller.activeProject!.nodes[floatId]!;
      expect(attached.parentId, 'stage_2');
      expect(attached.isFreePositioned, false);
      expect(attached.style.edgeStyle, isNull);

      // 5. 一键折叠到一级与全选可见节点
      controller.collapseToLevelOne();
      expect(controller.activeProject!.nodes['stage_1']!.isCollapsed, true);
      controller.selectAllVisibleNodes();
      expect(controller.selectedNodeIds.contains('s1_t1'), false);
      expect(controller.selectedNodeIds.contains('stage_1'), true);

      controller.expandAllNodes();
      expect(controller.activeProject!.nodes['stage_1']!.isCollapsed, false);
    });

    test('子树复制/剪切/粘贴、Markdown 原文与分段粘贴、以及多选批量移动与自由拖拽', () {
      // 1. 内部子树复制粘贴（保留样式与子节点）
      controller.updateNodeStyle(
        'stage_1',
        (s) => s.copyWith(shape: NodeShape.hexagon),
      );
      controller.selectNode('stage_1');
      final exportedMd = controller.copySelectedNodes();
      expect(exportedMd, isNotNull);
      expect(exportedMd, contains('阶段一'));
      expect(controller.hasInternalClipboard, true);

      final beforeCount = controller.activeProject!.nodes.length;
      final pasted = controller.pasteInternalSubtrees(targetParentId: 'stage_3');
      expect(pasted, 1);
      expect(controller.activeProject!.nodes.length, greaterThan(beforeCount + 3));
      final pastedNode =
          controller.activeProject!.nodes[controller.selectedNodeId!]!;
      expect(pastedNode.style.shape, NodeShape.hexagon);
      expect(pastedNode.childrenIds.length, 4);

      // 2. 剪切非根节点并撤销
      final cutMd = controller.cutSelectedNodes();
      expect(cutMd, isNotNull);
      expect(controller.activeProject!.nodes.containsKey(pastedNode.id), false);
      controller.undo();
      expect(controller.activeProject!.nodes.containsKey(pastedNode.id), true);

      // 3. 外部 Markdown 解析：原文粘贴 vs 自动分段粘贴
      const sampleMd = '# 阶段计划\n- 核心开发\n  - 接口联调\n- 提测上线';
      expect(shouldPromptMarkdownPasteChoice(sampleMd), true);
      expect(shouldPromptMarkdownPasteChoice('普通单行文本'), false);
      final parsed = parseMarkdownOutlineForPaste(sampleMd);
      expect(countDraftNodes(parsed), 4);
      expect(parsed.length, 1);
      expect(parsed.first.children.length, 2);
      expect(parsed.first.children.first.children.length, 1);

      final rawId = controller.pasteRawTextAsNode(
        sampleMd,
        targetParentId: 'stage_2',
      );
      expect(rawId, isNotNull);
      expect(controller.activeProject!.nodes[rawId!]!.title, sampleMd);

      final splitAdded = controller.pasteMarkdownSplitAsNodes(
        sampleMd,
        targetParentId: 'stage_2',
      );
      expect(splitAdded, 4);

      // 4. 自动模式多选批量移动（moveNodes）与自由模式多选同步拖拽
      expect(
        controller.moveNodes(['s1_t1', 's1_t2'], 'stage_3', DropZone.inside),
        true,
      );
      expect(controller.activeProject!.nodes['s1_t1']!.parentId, 'stage_3');
      expect(controller.activeProject!.nodes['s1_t2']!.parentId, 'stage_3');

      controller.beginFreeDrag(
        's1_t1',
        const Offset(100, 100),
        multiOrigins: const {
          's1_t1': Offset(100, 100),
          's1_t2': Offset(100, 160),
        },
      );
      controller.updateFreePositionLive('s1_t1', const Offset(50, -30));
      controller.endFreeDrag();
      expect(
        controller.activeProject!.nodes['s1_t1']!.freePosition,
        const Offset(150, 70),
      );
      expect(
        controller.activeProject!.nodes['s1_t2']!.freePosition,
        const Offset(150, 130),
      );
    });
  });
}
