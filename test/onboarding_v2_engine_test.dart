import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/onboarding_state.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/tutorial_project_factory.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/state/onboarding_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}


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
  Future<void> saveProject(MindMapProject project) async =>
      projects[project.id] = project;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('TutorialProjectFactory 与 MindMapController 教学项目闭环', () {
    test('生成完整固定 ID 结构、有效自由节点、可折叠子分支、任务节点且全量文案零竞品痕迹', () {
      final project = TutorialProjectFactory.create();

      expect(project.id, TutorialProjectFactory.tutorialProjectId);
      expect(project.rootNodeId, TutorialProjectFactory.rootNodeId);
      expect(project.name, 'ExMind 上手示例');
      expect(project.canvasStyle.structure, MapStructure.mindMap);
      expect(project.canvasStyle.rainbowBranch, isTrue);
      expect(project.canvasStyle.colorSchemeId, 'colorful');

      // 分支侧向检查
      expect(
        project.nodes[TutorialProjectFactory.branchCoreId]?.branchSide,
        1,
      );
      expect(
        project.nodes[TutorialProjectFactory.branchStyleId]?.branchSide,
        1,
      );
      expect(
        project.nodes[TutorialProjectFactory.branchAdvancedId]?.branchSide,
        -1,
      );

      // 关键练习节点属性检查
      final taskNode = project.nodes[TutorialProjectFactory.nodeTaskId]!;
      expect(taskNode.isTask, isTrue);
      expect(taskNode.isDone, isFalse);

      final foldNode = project.nodes[TutorialProjectFactory.nodeFoldId]!;
      expect(
        foldNode.childrenIds,
        <String>[
          TutorialProjectFactory.foldChildAId,
          TutorialProjectFactory.foldChildBId,
        ],
      );

      final deliverableNode =
          project.nodes[TutorialProjectFactory.advDeliverableId]!;
      expect(deliverableNode.isDeliverable, isTrue);

      final noteNode = project.nodes[TutorialProjectFactory.nodeNoteId]!;
      expect(noteNode.hasNote, isTrue);

      // 自由浮动节点完全兼容 MindMapController.addFloatingNodeAt 结构与布局引擎
      final orphan = project.nodes[TutorialProjectFactory.freeOrphanId]!;
      expect(orphan.isFreePositioned, isTrue);
      expect(orphan.isFloating, isTrue);
      expect(orphan.freePosition, const Offset(260, 220));
      expect(orphan.parentId, TutorialProjectFactory.rootNodeId);
      expect(
        project.rootNode!.childrenIds,
        contains(TutorialProjectFactory.freeOrphanId),
      );

      final layout = const TreeLayoutEngine().compute(project);
      expect(
        layout.nodeRects.containsKey(TutorialProjectFactory.freeOrphanId),
        isTrue,
      );
      final orphanEdges = layout.edges
          .where((e) => e.childId == TutorialProjectFactory.freeOrphanId)
          .toList();
      expect(
        orphanEdges.every((e) => e.style == EdgeStyle.none),
        isTrue,
      );

      // 全量文案去痕 + 去 AI 味校验（零第三方导图名称、零感叹号、零装饰 Emoji）
      final forbiddenPattern = RegExp(r'\bxmind\b', caseSensitive: false);
      final aiPunctPattern = RegExp(r'[!！👋✨🔥🚀💰⚠️✅⏳]');
      void checkCleanCopy(String text) {
        expect(forbiddenPattern.hasMatch(text), isFalse);
        expect(aiPunctPattern.hasMatch(text), isFalse, reason: '存在感叹号或装饰 Emoji: $text');
      }
      for (final node in project.nodes.values) {
        checkCleanCopy(node.title);
        checkCleanCopy(node.note);
      }
      for (final step in OnboardingCatalog.productTourSteps) {
        checkCleanCopy(step.title);
        checkCleanCopy(step.description);
        if (step.tip != null) checkCleanCopy(step.tip!);
      }
      for (final step in OnboardingCatalog.walkthroughSteps) {
        checkCleanCopy(step.title);
        checkCleanCopy(step.instruction);
        checkCleanCopy(step.completionSummary);
        if (step.coachMark != null) {
          checkCleanCopy(step.coachMark!.title);
          checkCleanCopy(step.coachMark!.message);
        }
      }
      for (final item in OnboardingCatalog.checklistItems) {
        checkCleanCopy(item.title);
        checkCleanCopy(item.subtitle);
      }
      for (final lesson in OnboardingCatalog.deferredLessons.values) {
        checkCleanCopy(lesson.title);
        checkCleanCopy(lesson.promptQuestion);
        checkCleanCopy(lesson.summary);
        for (final s in lesson.steps) {
          checkCleanCopy(s.title);
          checkCleanCopy(s.description);
          if (s.keyTip != null) checkCleanCopy(s.keyTip!);
        }
      }
    });

    test('openOrResetTutorialProject 支持创建、保留改动重进、从回收站恢复与一键重置', () async {
      final storage = _MemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      // 默认启动项目仍保持原开发路线图，不影响既有测试契约
      final starterId = ctrl.activeProject!.id;
      expect(ctrl.activeProject!.name, 'ExMind 开发路线图');
      expect(ctrl.isActiveProjectTutorial, isFalse);

      // 1. 首次打开教学项目
      await ctrl.openOrResetTutorialProject();
      expect(ctrl.isActiveProjectTutorial, isTrue);
      expect(ctrl.activeProject!.id, TutorialProjectFactory.tutorialProjectId);
      expect(ctrl.projects.length, 2);

      // 2. 在教学项目中做改动，切回原项目后再以 reset: false 切回 -> 改动完整保留
      ctrl.renameNode(TutorialProjectFactory.nodeEditId, '我修改过的练习节点');
      await ctrl.switchProject(starterId);
      expect(ctrl.isActiveProjectTutorial, isFalse);

      await ctrl.openOrResetTutorialProject(reset: false);
      expect(ctrl.isActiveProjectTutorial, isTrue);
      expect(
        ctrl.activeProject!.nodes[TutorialProjectFactory.nodeEditId]!.title,
        '我修改过的练习节点',
      );

      // 3. 将教学项目移入回收站后，再次 openOrResetTutorialProject(reset: false) 自动恢复并打开
      await ctrl.moveProjectToTrash(TutorialProjectFactory.tutorialProjectId);
      expect(ctrl.isActiveProjectTutorial, isFalse);
      expect(
        ctrl.trashedProjects
            .any((p) => p.id == TutorialProjectFactory.tutorialProjectId),
        isTrue,
      );

      await ctrl.openOrResetTutorialProject(reset: false);
      expect(ctrl.isActiveProjectTutorial, isTrue);
      expect(
        ctrl.trashedProjects
            .any((p) => p.id == TutorialProjectFactory.tutorialProjectId),
        isFalse,
      );
      expect(
        ctrl.activeProject!.nodes[TutorialProjectFactory.nodeEditId]!.title,
        '我修改过的练习节点',
      );

      // 4. reset: true 重置教学项目回出厂干净态
      await ctrl.openOrResetTutorialProject(reset: true);
      expect(ctrl.isActiveProjectTutorial, isTrue);
      expect(
        ctrl.activeProject!.nodes[TutorialProjectFactory.nodeEditId]!.title,
        TutorialProjectFactory.initialEditNodeTitle,
      );
      expect(
        ctrl.activeProject!.nodes[TutorialProjectFactory.freeOrphanId]!
            .isFloating,
        isTrue,
      );
    });
  });

  group('Mode 1 Product Tour 导航与跳转', () {
    test('4 步前进/后退并在末步自动无缝衔接 5 步实战演练，支持跳过进入或静默退出', () async {
      final mindMap = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      await mindMap.initialize();
      addTearDown(mindMap.dispose);

      final onboarding = OnboardingController(
        mindMapController: mindMap,
        persist: true,
      );
      await onboarding.initialize();
      addTearDown(onboarding.dispose);

      await onboarding.startTutorialExperience(startWithTour: true);
      expect(mindMap.isActiveProjectTutorial, isTrue);
      expect(onboarding.activeMode, OnboardingMode.productTour);
      expect(onboarding.tourSteps.length, 4);
      expect(onboarding.tourStepIndex, 0);
      expect(onboarding.currentTourStep!.id, 'tour_canvas');
      expect(onboarding.activeAnchorId, OnboardingAnchorId.canvasWorkspace);

      onboarding.nextTourStep();
      expect(onboarding.tourStepIndex, 1);
      expect(onboarding.currentTourStep!.id, 'tour_toolbar');
      expect(onboarding.activeAnchorId, OnboardingAnchorId.topCenterToolbar);

      onboarding.prevTourStep();
      expect(onboarding.tourStepIndex, 0);

      onboarding.nextTourStep(); // 1
      onboarding.nextTourStep(); // 2 (tour_inspector)
      expect(
        onboarding.activeAnchorId,
        OnboardingAnchorId.topRightInspectorToggle,
      );
      onboarding.nextTourStep(); // 3 (tour_navigation)
      expect(onboarding.currentTourStep!.id, 'tour_navigation');
      expect(onboarding.activeAnchorId, OnboardingAnchorId.topLeftHomeButton);

      // 末步继续 -> 标记导览完成并直接进入 Walkthrough 第 1 步
      onboarding.nextTourStep();
      expect(onboarding.tourCompleted, isTrue);
      expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
      expect(onboarding.walkthroughStepIndex, 0);
      expect(onboarding.currentWalkthroughStep!.id, WalkthroughStepIds.addChild);
      expect(onboarding.checklistVisible, isTrue);

      // 再次测试 skipProductTour(enterWalkthrough: false)
      onboarding.startProductTour();
      expect(onboarding.activeMode, OnboardingMode.productTour);
      onboarding.skipProductTour(enterWalkthrough: false);
      expect(onboarding.activeMode, OnboardingMode.none);
      expect(onboarding.tourCompleted, isTrue);
      expect(onboarding.checklistVisible, isTrue);

      // 测试 skipProductTour(enterWalkthrough: true)
      onboarding.startProductTour();
      onboarding.skipProductTour(enterWalkthrough: true);
      expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
    });
  });

  group('Mode 2 Interactive Walkthrough 自动完成检测与 Mode 3/4/5 联动', () {
    test('完整跑通 5 步真实画布编辑自动判定，自动打勾 Checklist 并触发完成庆祝', () async {
      final mindMap = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      await mindMap.initialize();
      addTearDown(mindMap.dispose);

      final onboarding = OnboardingController(
        mindMapController: mindMap,
        persist: true,
      );
      await onboarding.initialize();
      addTearDown(onboarding.dispose);

      await onboarding.startTutorialExperience(startWithTour: false);
      expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
      expect(onboarding.currentWalkthroughStep!.id, WalkthroughStepIds.addChild);
      expect(onboarding.activeCoachMark?.anchor, OnboardingAnchorId.topCenterAddChild);
      expect(onboarding.completedChecklistCount, 0);
      expect(onboarding.totalChecklistCount, 7);

      // Step 1: addChildNode -> 自动完成 wt_add_child 并前进至 wt_edit_title
      final addedId = mindMap.addChildNode(
        TutorialProjectFactory.nodeAddId,
        startEdit: false,
      );
      expect(addedId, isNotNull);
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.addChild),
        isTrue,
      );
      expect(
        onboarding.isChecklistItemCompleted(OnboardingChecklistIds.addChild),
        isTrue,
      );
      expect(onboarding.lastCompletionToast, isNotNull);
      expect(onboarding.currentWalkthroughStep!.id, WalkthroughStepIds.editTitle);

      // Step 2: 进入编辑态或空标题不会误判；正式 renameNode 后自动完成
      mindMap.startEditing(TutorialProjectFactory.nodeEditId);
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.editTitle),
        isFalse,
      );
      mindMap.renameNode(TutorialProjectFactory.nodeEditId, '   ');
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.editTitle),
        isFalse,
      );
      mindMap.renameNode(TutorialProjectFactory.nodeEditId, '我的第一个实战节点');
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.editTitle),
        isTrue,
      );
      expect(onboarding.currentWalkthroughStep!.id, WalkthroughStepIds.taskOrFold);

      // Step 3: toggleDone 完成首个任务 -> 自动前进至 wt_style_node
      mindMap.toggleDone(TutorialProjectFactory.nodeTaskId);
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.taskOrFold),
        isTrue,
      );
      expect(onboarding.currentWalkthroughStep!.id, WalkthroughStepIds.styleNode);
      expect(onboarding.activeCoachMark?.anchor, OnboardingAnchorId.nodeQuickBar);

      // Step 4: updateNodeStyle 换色/换形状 -> 自动前进至 wt_connect_or_relate
      mindMap.updateNodeStyle(
        TutorialProjectFactory.nodeStyleId,
        (s) => s.copyWith(
          shape: NodeShape.capsule,
          accentColorHex: '#EF4444',
        ),
      );
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.styleNode),
        isTrue,
      );
      expect(
        onboarding.currentWalkthroughStep!.id,
        WalkthroughStepIds.connectOrRelate,
      );

      // Step 5: attachFloatingNodesToParent 连接自由节点 -> 全部 5 步实战圆满结束
      final attached = mindMap.attachFloatingNodesToParent(
        <String>[TutorialProjectFactory.freeOrphanId],
        TutorialProjectFactory.branchStyleId,
      );
      expect(attached, isTrue);
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.connectOrRelate),
        isTrue,
      );
      expect(onboarding.isAllWalkthroughCompleted, isTrue);
      expect(onboarding.activeMode, OnboardingMode.none);
      expect(onboarding.walkthroughCelebrationVisible, isTrue);
      expect(onboarding.pausedWalkthroughIndex, isNull);
      expect(onboarding.completedChecklistCount, 5);
      expect(onboarding.checklistProgress, closeTo(5 / 7, 1e-9));
      expect(mindMap.hasCompletedOnboarding, isTrue);

      // 进阶 Checklist 项：点击跳转 Spotlight 并标记完成
      onboarding.jumpToChecklistItem(OnboardingChecklistIds.projectHome);
      expect(onboarding.activeMode, OnboardingMode.featureSpotlight);
      expect(
        onboarding.currentSpotlightLesson!.anchor,
        OnboardingAnchorId.topLeftHomeButton,
      );
      onboarding.nextSpotlightStep();
      expect(onboarding.activeMode, OnboardingMode.none);
      expect(
        onboarding.isChecklistItemCompleted(OnboardingChecklistIds.projectHome),
        isTrue,
      );

      onboarding.markChecklistCompleted(OnboardingChecklistIds.aiHarness);
      expect(onboarding.completedChecklistCount, 7);
      expect(onboarding.checklistProgress, 1.0);
      expect(onboarding.isAllChecklistCompleted, isTrue);
    });

    test('支持替代路径自动判定（折叠分支、Markdown 加粗、添加跨分支联系线）且非教学项目不误触发', () async {
      final mindMap = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      await mindMap.initialize();
      addTearDown(mindMap.dispose);
      final starterId = mindMap.activeProject!.id;

      final onboarding = OnboardingController(
        mindMapController: mindMap,
        persist: false,
      );
      await onboarding.initialize();
      addTearDown(onboarding.dispose);

      await onboarding.startTutorialExperience(startWithTour: false);

      // 切到非教学项目时操作不会误触发教学判定
      await mindMap.switchProject(starterId);
      mindMap.addChildNode(mindMap.activeProject!.rootNodeId, startEdit: false);
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.addChild),
        isFalse,
      );

      // 切回教学项目，逐个测试替代完成方式
      await mindMap.openOrResetTutorialProject();

      // Step 3 替代路径：折叠 tut_node_fold
      onboarding.jumpToChecklistItem(OnboardingChecklistIds.taskOrFold);
      expect(onboarding.currentWalkthroughStep!.id, WalkthroughStepIds.taskOrFold);
      mindMap.toggleCollapse(TutorialProjectFactory.nodeFoldId);
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.taskOrFold),
        isTrue,
      );

      // Step 4 替代路径：使用 Markdown 行内加粗
      onboarding.jumpToChecklistItem(OnboardingChecklistIds.styleNode);
      expect(onboarding.currentWalkthroughStep!.id, WalkthroughStepIds.styleNode);
      mindMap.toggleNodeMarkdownFormat(
        TutorialProjectFactory.nodeStyleId,
        MdInlineFormat.bold,
      );
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.styleNode),
        isTrue,
      );

      // Step 5 替代路径：添加跨分支联系线
      onboarding.jumpToChecklistItem(OnboardingChecklistIds.connectOrRelate);
      expect(
        onboarding.currentWalkthroughStep!.id,
        WalkthroughStepIds.connectOrRelate,
      );
      final relId = mindMap.addRelationship(
        TutorialProjectFactory.nodeAddId,
        TutorialProjectFactory.nodeStyleId,
        label: '联动演示',
      );
      expect(relId, isNotNull);
      expect(
        onboarding.isWalkthroughStepCompleted(WalkthroughStepIds.connectOrRelate),
        isTrue,
      );
    });

    test('Mode 3 独立 CoachMark 与实战内置 CoachMark 互不干扰', () async {
      final mindMap = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      await mindMap.initialize();
      addTearDown(mindMap.dispose);

      final onboarding = OnboardingController(
        mindMapController: mindMap,
        persist: false,
      );
      await onboarding.initialize();
      addTearDown(onboarding.dispose);

      const customCue = CoachMarkCue(
        id: 'cm_custom',
        anchor: OnboardingAnchorId.bottomRightZoomPill,
        title: '缩放小地图',
        message: '点这里可一键居中整张导图。',
      );
      onboarding.showCoachMark(customCue);
      expect(onboarding.activeMode, OnboardingMode.coachMark);
      expect(onboarding.activeCoachMark?.id, 'cm_custom');
      onboarding.dismissCoachMark();
      expect(onboarding.activeMode, OnboardingMode.none);
      expect(onboarding.activeCoachMark, isNull);

      // 实战进行中关闭 CoachMark 不退出 Walkthrough
      await onboarding.startTutorialExperience(startWithTour: false);
      expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
      expect(onboarding.activeCoachMark, isNotNull);
      onboarding.dismissCoachMark();
      expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
      expect(onboarding.activeCoachMark, isNull);
    });
  });

  group('断点持久化与恢复（中断 / 跳过 / 暂停 / 重进）', () {
    test('中途完成部分步骤、跳过并暂停后，重启控制器精确恢复进度与断点位置', () async {
      final mindMap = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      await mindMap.initialize();
      addTearDown(mindMap.dispose);

      final ctrl1 = OnboardingController(
        mindMapController: mindMap,
        persist: true,
      );
      await ctrl1.initialize();

      await ctrl1.startTutorialExperience(startWithTour: false);
      // 完成第 1 步（索引 0）-> 自动前进到第 2 步（索引 1）
      mindMap.addChildNode(TutorialProjectFactory.nodeAddId, startEdit: false);
      expect(ctrl1.walkthroughStepIndex, 1);

      // 跳过第 2 步 -> 进入第 3 步（索引 2）
      ctrl1.skipCurrentWalkthroughStep();
      expect(ctrl1.walkthroughStepIndex, 2);
      expect(
        ctrl1.isWalkthroughStepCompleted(WalkthroughStepIds.editTitle),
        isFalse,
      );

      // 折叠 Checklist 并暂停实战
      ctrl1.setChecklistExpanded(false);
      ctrl1.pauseWalkthrough();
      expect(ctrl1.activeMode, OnboardingMode.none);
      expect(ctrl1.pausedWalkthroughIndex, 2);
      expect(ctrl1.hasPausedWalkthrough, isTrue);

      await ctrl1.flushPersistence();
      ctrl1.dispose();

      // 模拟应用重启：新建 OnboardingController 读取 SharedPreferences
      final ctrl2 = OnboardingController(
        mindMapController: mindMap,
        persist: true,
      );
      await ctrl2.initialize();
      addTearDown(ctrl2.dispose);

      expect(ctrl2.hasStartedFirstRun, isTrue);
      expect(
        ctrl2.isWalkthroughStepCompleted(WalkthroughStepIds.addChild),
        isTrue,
      );
      expect(
        ctrl2.isChecklistItemCompleted(OnboardingChecklistIds.addChild),
        isTrue,
      );
      expect(
        ctrl2.isWalkthroughStepCompleted(WalkthroughStepIds.editTitle),
        isFalse,
      );
      expect(ctrl2.checklistVisible, isTrue);
      expect(ctrl2.checklistExpanded, isFalse);
      expect(ctrl2.pausedWalkthroughIndex, 2);
      expect(ctrl2.hasPausedWalkthrough, isTrue);

      // 重新进入实战 -> 直接从断点索引 2（wt_task_or_fold）继续！
      ctrl2.startWalkthrough();
      expect(ctrl2.activeMode, OnboardingMode.interactiveWalkthrough);
      expect(ctrl2.walkthroughStepIndex, 2);
      expect(ctrl2.currentWalkthroughStep!.id, WalkthroughStepIds.taskOrFold);
    });
  });

  group('延迟按需教学（Deferred Feature Teaching）', () {
    test('首次触发先弹窗询问，接受后进入 Spotlight；拒绝后不再重复；neverAskAgain 全局静默并持久化', () async {
      final mindMap = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      await mindMap.initialize();
      addTearDown(mindMap.dispose);

      final ctrl = OnboardingController(
        mindMapController: mindMap,
        persist: true,
      );
      await ctrl.initialize();

      // 1. 活跃导览 / 实战期间不打扰用户（返回 false）
      ctrl.startProductTour();
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.freeLayoutMode),
        isFalse,
      );
      expect(ctrl.pendingDeferredPrompt, isNull);
      ctrl.skipProductTour(enterWalkthrough: false);

      // 2. 空闲状态首次触发 freeLayoutMode -> 返回 true 并暴露 pendingDeferredPrompt
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.freeLayoutMode),
        isTrue,
      );
      expect(ctrl.pendingDeferredPrompt, DeferredFeatureKind.freeLayoutMode);
      expect(ctrl.pendingDeferredLesson?.estimatedTime, '约 15 秒');

      // 已有待确认弹窗时不叠弹第二个
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.deliverablesHub),
        isFalse,
      );

      // 3. 用户点击「开始教学」-> 启动 2 步真实锚点 Spotlight 小课堂
      ctrl.acceptDeferredPrompt(DeferredFeatureKind.freeLayoutMode);
      expect(ctrl.pendingDeferredPrompt, isNull);
      expect(ctrl.activeMode, OnboardingMode.featureSpotlight);
      expect(ctrl.spotlightLessons.length, 2);
      expect(
        ctrl.currentSpotlightLesson!.anchor,
        OnboardingAnchorId.bottomLeftLayoutToggle,
      );

      // 跑完 2 步 Spotlight -> 记录为 deferredCompletedKinds 且退出 Spotlight
      ctrl.nextSpotlightStep();
      expect(
        ctrl.currentSpotlightLesson!.anchor,
        OnboardingAnchorId.canvasWorkspace,
      );
      ctrl.nextSpotlightStep();
      expect(ctrl.activeMode, OnboardingMode.none);
      expect(
        ctrl.deferredCompletedKinds,
        contains(DeferredFeatureKind.freeLayoutMode.name),
      );
      expect(ctrl.lastCompletionToast, contains('自由拖动模式'));

      // 已教学过的功能不会再次弹窗询问
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.freeLayoutMode),
        isFalse,
      );

      // 4. 首次触发 deliverablesHub，用户点击「暂不需要」-> 记录已询问，不再重弹
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.deliverablesHub),
        isTrue,
      );
      ctrl.declineDeferredPrompt(DeferredFeatureKind.deliverablesHub);
      expect(ctrl.pendingDeferredPrompt, isNull);
      expect(ctrl.activeMode, OnboardingMode.none);
      expect(
        ctrl.deferredPromptedKinds,
        contains(DeferredFeatureKind.deliverablesHub.name),
      );
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.deliverablesHub),
        isFalse,
      );

      // 5. 首次触发 multiSheetTabs，用户勾选「不再提示」-> 全局静默且重启后依然生效
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.multiSheetTabs),
        isTrue,
      );
      ctrl.declineDeferredPrompt(
        DeferredFeatureKind.multiSheetTabs,
        neverAskAgain: true,
      );
      expect(ctrl.neverAskDeferredFeatures, isTrue);
      expect(
        ctrl.maybePromptDeferredFeature(
          DeferredFeatureKind.relationshipAndAnnotations,
        ),
        isFalse,
      );
      expect(
        ctrl.maybePromptDeferredFeature(DeferredFeatureKind.localMcpHarness),
        isFalse,
      );

      await ctrl.flushPersistence();
      ctrl.dispose();

      // 重启验证持久化状态
      final ctrl2 = OnboardingController(
        mindMapController: mindMap,
        persist: true,
      );
      await ctrl2.initialize();
      addTearDown(ctrl2.dispose);

      expect(ctrl2.neverAskDeferredFeatures, isTrue);
      expect(
        ctrl2.deferredCompletedKinds,
        contains(DeferredFeatureKind.freeLayoutMode.name),
      );
      expect(
        ctrl2.deferredPromptedKinds,
        containsAll(<String>[
          DeferredFeatureKind.freeLayoutMode.name,
          DeferredFeatureKind.deliverablesHub.name,
          DeferredFeatureKind.multiSheetTabs.name,
        ]),
      );
      expect(
        ctrl2.maybePromptDeferredFeature(DeferredFeatureKind.projectHome),
        isFalse,
      );
    });
  });
}
