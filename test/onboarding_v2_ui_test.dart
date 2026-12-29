import 'package:aether_ui/aether_ui.dart';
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
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<void> deleteNodeChat(String chatKey) async => _chats.remove(chatKey);

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    _chats.removeWhere((k, _) => k.startsWith('${projectId}__'));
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
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async =>
      _chats[history.nodeId] = history;

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

Widget _buildWorkbenchHarness({
  required MindMapController controller,
  required OnboardingController onboardingController,
  bool enableAutoOnboarding = true,
  Brightness brightness = Brightness.light,
}) {
  final aether = AppTheme.aetherData(
    brightness: brightness,
  );
  final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());
  return MaterialApp(
    theme: material,
    home: AetherTheme(
      data: aether,
      child: AetherOverlayHost(
        child: WorkbenchPage(
          controller: controller,
          onboardingController: onboardingController,
          enableAutoOnboarding: enableAutoOnboarding,
          persistOnboarding: false,
        ),
      ),
    ),
  );
}

Future<void> _pumpFrames(WidgetTester tester, {int count = 6}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('五模式交互式新手引导与延后教学端到端 UI 测试', () {
    testWidgets(
      '完整走通：示例导图启动 -> Mode 1 Product Tour -> Mode 2 Walkthrough + Mode 3 Coach Marks + Mode 5 Checklist 全 5 步实战与通关',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1360, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controller = MindMapController(
          storage: _MemStorage(),
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await controller.initialize();
        final onboarding = OnboardingController(
          mindMapController: controller,
          persist: false,
        );
        await onboarding.initialize();
        addTearDown(() {
          onboarding.dispose();
          controller.dispose();
        });

        await tester.pumpWidget(
          _buildWorkbenchHarness(
            controller: controller,
            onboardingController: onboarding,
            enableAutoOnboarding: true,
          ),
        );
        await _pumpFrames(tester, count: 10);

        // 显式开启实例教学示例项目 + Product Tour
        await onboarding.startTutorialExperience(startWithTour: true);
        await _pumpFrames(tester, count: 10);

        expect(controller.isActiveProjectTutorial, isTrue);
        expect(
          controller.activeProject?.id,
          TutorialProjectFactory.tutorialProjectId,
        );
        expect(onboarding.activeMode, OnboardingMode.productTour);

        // Mode 1: Product Tour 4 步逐一推进，并验证导览卡片落在可见视口内
        expect(find.byKey(const ValueKey('onboarding_tour_overlay')), findsOneWidget);
        expect(find.byKey(const ValueKey('onboarding_tour_card')), findsOneWidget);
        expect(find.text('画布操作'), findsOneWidget);

        final tourCardRect1 = tester.getRect(
          find.byKey(const ValueKey('onboarding_tour_card')),
        );
        expect(tourCardRect1.width, greaterThan(160));
        expect(tourCardRect1.left, greaterThanOrEqualTo(0));
        expect(tourCardRect1.right, lessThanOrEqualTo(1360));

        // 第 2 步：顶部工具栏
        await tester.tap(find.byKey(const ValueKey('onboarding_tour_next_btn')));
        await _pumpFrames(tester);
        expect(onboarding.tourStepIndex, 1);
        expect(find.text('编辑工具栏'), findsOneWidget);

        // 支持回退上一步再前进
        await tester.tap(find.byKey(const ValueKey('onboarding_tour_prev_btn')));
        await _pumpFrames(tester);
        expect(onboarding.tourStepIndex, 0);

        // 依次走完 4 步进入 5 步实战演练
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.byKey(const ValueKey('onboarding_tour_next_btn')));
          await _pumpFrames(tester, count: 8);
        }

        // Mode 2 (Walkthrough) + Mode 3 (Coach Mark) + Mode 5 (Checklist) 同时激活且非阻塞
        expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
        expect(
          find.byKey(const ValueKey('onboarding_walkthrough_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('onboarding_coach_mark')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('onboarding_checklist_card')),
          findsOneWidget,
        );

        // Coach Mark 必须绑定到真实控件位置，而非错位到 (0,0)
        final coachRect = tester.getRect(
          find.byKey(const ValueKey('onboarding_coach_mark')),
        );
        expect(coachRect.width, greaterThan(120));
        expect(coachRect.top, greaterThan(20));
        expect(coachRect.left, greaterThanOrEqualTo(0));
        expect(coachRect.right, lessThanOrEqualTo(1360));

        // 实战 Step 1：为 tut_node_add 添加子节点（直接响应主流程操作，不被引导阻断）
        expect(onboarding.walkthroughStepIndex, 0);
        controller.selectNode(TutorialProjectFactory.nodeAddId);
        controller.addChildNode(
          TutorialProjectFactory.nodeAddId,
          startEdit: false,
        );
        await _pumpFrames(tester, count: 8);
        expect(onboarding.walkthroughStepIndex, 1);
        expect(onboarding.completedChecklistCount, 1);

        // 实战 Step 2：修改 tut_node_edit 标题并提交
        controller.startEditing(TutorialProjectFactory.nodeEditId);
        controller.renameNode(TutorialProjectFactory.nodeEditId, '已掌握行内编辑');
        await _pumpFrames(tester, count: 8);
        expect(onboarding.walkthroughStepIndex, 2);
        expect(onboarding.completedChecklistCount, 2);

        // 实战 Step 3：勾选 tut_node_task 任务完成
        controller.toggleDone(TutorialProjectFactory.nodeTaskId);
        await _pumpFrames(tester, count: 8);
        expect(onboarding.walkthroughStepIndex, 3);
        expect(onboarding.completedChecklistCount, 3);

        // 实战 Step 4：修改 tut_node_style 外观样式（验证悬浮快捷条与 Coach Mark 协作）
        controller.updateNodeStyle(
          TutorialProjectFactory.nodeStyleId,
          (s) => s.copyWith(shape: NodeShape.capsule),
        );
        await _pumpFrames(tester, count: 8);
        expect(onboarding.walkthroughStepIndex, 4);
        expect(onboarding.completedChecklistCount, 4);

        // 实战 Step 5：把独立自由节点连入分支
        controller.attachFloatingNodesToParent(
          <String>[TutorialProjectFactory.freeOrphanId],
          TutorialProjectFactory.branchStyleId,
        );
        await _pumpFrames(tester, count: 8);

        expect(onboarding.isAllWalkthroughCompleted, isTrue);
        expect(onboarding.completedChecklistCount, 5);
        expect(
          find.byKey(const ValueKey('onboarding_walkthrough_celebration')),
          findsOneWidget,
        );

        // 关闭通关庆贺卡，等待自动提示 Toast 消失
        await tester.tap(
          find.byKey(const ValueKey('onboarding_celebration_close_btn')),
        );
        await _pumpFrames(tester);
        expect(
          find.byKey(const ValueKey('onboarding_walkthrough_celebration')),
          findsNothing,
        );
        await tester.pump(const Duration(seconds: 5));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '暂停/恢复、跳过、清单折叠与重置示例导图保持状态一致，且点击进阶清单项启动 Mode 4 Feature Spotlight',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1360, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controller = MindMapController(
          storage: _MemStorage(),
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await controller.initialize();
        final onboarding = OnboardingController(
          mindMapController: controller,
          persist: false,
        );
        await onboarding.initialize();
        addTearDown(() {
          onboarding.dispose();
          controller.dispose();
        });

        await tester.pumpWidget(
          _buildWorkbenchHarness(
            controller: controller,
            onboardingController: onboarding,
            enableAutoOnboarding: false,
          ),
        );
        await _pumpFrames(tester);

        await onboarding.startTutorialExperience(startWithTour: false);
        await _pumpFrames(tester, count: 8);

        // 跳过第 1 步到第 2 步，再暂停实战
        await tester.tap(find.byKey(const ValueKey('onboarding_wt_skip_btn')));
        await _pumpFrames(tester);
        expect(onboarding.walkthroughStepIndex, 1);

        await tester.tap(find.byKey(const ValueKey('onboarding_wt_pause_btn')));
        await _pumpFrames(tester);
        expect(onboarding.activeMode, OnboardingMode.none);
        expect(onboarding.hasPausedWalkthrough, isTrue);
        expect(
          find.byKey(const ValueKey('onboarding_checklist_resume_btn')),
          findsOneWidget,
        );

        // 收起清单为右下角胶囊，再点击胶囊展开
        await tester.tap(
          find.byKey(const ValueKey('onboarding_checklist_collapse_btn')),
        );
        await _pumpFrames(tester);
        expect(
          find.byKey(const ValueKey('onboarding_checklist_pill')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('onboarding_checklist_pill')),
        );
        await _pumpFrames(tester);
        expect(
          find.byKey(const ValueKey('onboarding_checklist_card')),
          findsOneWidget,
        );

        // 点击「继续实战演练」应准确回到暂停前的第 2 步
        await tester.tap(
          find.byKey(const ValueKey('onboarding_checklist_resume_btn')),
        );
        await _pumpFrames(tester);
        expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
        expect(onboarding.walkthroughStepIndex, 1);

        // 点击进阶清单「打开统一项目主页」-> 启动 Mode 4 Feature Spotlight
        final homeChecklistItem = find.byKey(
          const ValueKey('onboarding_checklist_item_chk_project_home'),
        );
        await tester.ensureVisible(homeChecklistItem);
        await _pumpFrames(tester, count: 3);
        await tester.tap(homeChecklistItem);
        await _pumpFrames(tester, count: 6);

        expect(onboarding.activeMode, OnboardingMode.featureSpotlight);
        expect(
          find.byKey(const ValueKey('onboarding_spotlight_overlay')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('onboarding_spotlight_card')),
          findsOneWidget,
        );

        // 按 Esc 可安全关闭聚光灯，不锁死主界面
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await _pumpFrames(tester);
        expect(onboarding.activeMode, OnboardingMode.none);

        // 点击清单底部「重置示例导图」应完整复原练习节点并重启进度
        controller.addChildNode(
          TutorialProjectFactory.nodeAddId,
          startEdit: false,
        );
        await _pumpFrames(tester);
        await tester.tap(
          find.byKey(const ValueKey('onboarding_checklist_reset_btn')),
        );
        await _pumpFrames(tester, count: 8);
        expect(
          controller.activeProject?.nodes[TutorialProjectFactory.nodeAddId]
              ?.childrenIds,
          isEmpty,
        );
        expect(onboarding.completedChecklistCount, 0);
        expect(onboarding.activeMode, OnboardingMode.interactiveWalkthrough);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '非必要功能延迟按需教学：首次触发弹「是否开始教学？」，支持接受进聚光灯、暂不需要、不再提示',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1360, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controller = MindMapController(
          storage: _MemStorage(),
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await controller.initialize();
        controller.markOnboardingCompleted();
        final onboarding = OnboardingController(
          mindMapController: controller,
          persist: false,
        );
        await onboarding.initialize();
        addTearDown(() {
          onboarding.dispose();
          controller.dispose();
        });

        await tester.pumpWidget(
          _buildWorkbenchHarness(
            controller: controller,
            onboardingController: onboarding,
            enableAutoOnboarding: true,
          ),
        );
        await _pumpFrames(tester, count: 6);

        // 1. 首次切换「自由拖动模式」-> 弹出「是否开始教学？」询问弹窗
        await tester.tap(find.byKey(const ValueKey('layout_free_btn')));
        await _pumpFrames(tester, count: 8);

        expect(find.text('是否开始教学？'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('deferred_teaching_accept_btn')),
          findsOneWidget,
        );

        // 点击「开始教学」-> 启动 Mode 4 Feature Spotlight（2 步小课堂）
        await tester.tap(
          find.byKey(const ValueKey('deferred_teaching_accept_btn')),
        );
        await _pumpFrames(tester, count: 8);

        expect(onboarding.activeMode, OnboardingMode.featureSpotlight);
        expect(
          find.byKey(const ValueKey('onboarding_spotlight_overlay')),
          findsOneWidget,
        );
        expect(find.text('切换排版模式'), findsOneWidget);

        // 依次完成 2 步聚光灯小课堂
        await tester.tap(
          find.byKey(const ValueKey('onboarding_spotlight_next_btn')),
        );
        await _pumpFrames(tester, count: 6);
        expect(find.text('微调与一键归位'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('onboarding_spotlight_next_btn')),
        );
        await _pumpFrames(tester, count: 6);
        expect(onboarding.activeMode, OnboardingMode.none);
        expect(
          onboarding.deferredCompletedKinds,
          contains(DeferredFeatureKind.freeLayoutMode.name),
        );

        // 再次切换到自由拖动模式，不再重复打扰
        await tester.tap(find.byKey(const ValueKey('layout_auto_btn')));
        await _pumpFrames(tester, count: 4);
        await tester.tap(find.byKey(const ValueKey('layout_free_btn')));
        await _pumpFrames(tester, count: 6);
        expect(find.text('是否开始教学？'), findsNothing);

        // 2. 首次打开「核心交付物汇总」-> 弹出询问弹窗，选择「暂不需要」
        await tester.tap(
          find.byKey(const ValueKey('open_deliverables_hub_btn')),
        );
        await _pumpFrames(tester, count: 8);
        expect(find.text('是否开始教学？'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('deferred_teaching_decline_btn')),
        );
        await _pumpFrames(tester, count: 6);
        expect(onboarding.activeMode, OnboardingMode.none);
        expect(
          onboarding.deferredPromptedKinds,
          contains(DeferredFeatureKind.deliverablesHub.name),
        );

        // 关闭成果汇总浮层（按 Esc）
        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await _pumpFrames(tester, count: 8);

        // 3. 首次新增画布标签页 -> 弹出询问弹窗，选择「不再提示这类教学」
        await tester.tap(find.byKey(const ValueKey('add_sheet_btn')));
        await _pumpFrames(tester, count: 8);
        expect(find.text('是否开始教学？'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('deferred_teaching_never_btn')),
        );
        await _pumpFrames(tester, count: 6);
        expect(onboarding.neverAskDeferredFeatures, isTrue);

        // 勾选不再提示后，首次打开项目主页也不会再弹窗打扰
        await tester.tap(find.byKey(const ValueKey('open_home_page_btn')));
        await _pumpFrames(tester, count: 8);
        expect(find.text('是否开始教学？'), findsNothing);

        await tester.pump(const Duration(seconds: 5));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('深色主题与窄屏窗口下五模式浮层均零溢出渲染', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await controller.initialize();
      final onboarding = OnboardingController(
        mindMapController: controller,
        persist: false,
      );
      await onboarding.initialize();
      addTearDown(() {
        onboarding.dispose();
        controller.dispose();
      });

      await tester.pumpWidget(
        _buildWorkbenchHarness(
          controller: controller,
          onboardingController: onboarding,
          enableAutoOnboarding: false,
          brightness: Brightness.dark,
        ),
      );
      await _pumpFrames(tester);

      // 窄屏深色模式：Tour -> Walkthrough + Coach Mark + Checklist -> Spotlight
      await onboarding.startTutorialExperience(startWithTour: true);
      await _pumpFrames(tester, count: 8);
      expect(find.byKey(const ValueKey('onboarding_tour_card')), findsOneWidget);

      onboarding.skipProductTour(enterWalkthrough: true);
      await _pumpFrames(tester, count: 8);
      expect(
        find.byKey(const ValueKey('onboarding_walkthrough_banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('onboarding_checklist_card')),
        findsOneWidget,
      );

      onboarding.replayDeferredLesson(DeferredFeatureKind.freeLayoutMode);
      await _pumpFrames(tester, count: 8);
      expect(
        find.byKey(const ValueKey('onboarding_spotlight_card')),
        findsOneWidget,
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '首次运行自动进入示例导图与导览，且支持从项目主页「实例教学示例」与引导页入口反复重进',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1360, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final controller = MindMapController(
          storage: _MemStorage(),
          persistAppearance: true,
          enableLocalBridge: false,
        );
        await controller.initialize();
        final onboarding = OnboardingController(
          mindMapController: controller,
          persist: false,
        );
        await onboarding.initialize();
        addTearDown(() {
          onboarding.dispose();
          controller.dispose();
        });

        // 模拟全新用户首次启动（hasCompletedOnboarding == false 且 enableAutoOnboarding == true）
        expect(controller.hasCompletedOnboarding, isFalse);
        await tester.pumpWidget(
          _buildWorkbenchHarness(
            controller: controller,
            onboardingController: onboarding,
            enableAutoOnboarding: true,
          ),
        );
        await _pumpFrames(tester, count: 12);

        // 自动加载示例导图并进入 Mode 1 Product Tour
        expect(controller.isActiveProjectTutorial, isTrue);
        expect(onboarding.activeMode, OnboardingMode.productTour);
        expect(find.byKey(const ValueKey('onboarding_tour_card')), findsOneWidget);

        // 用户跳过导览后切到项目主页，从主页左侧「实例教学示例」重新进入
        await tester.tap(find.byKey(const ValueKey('onboarding_tour_skip_btn')));
        await _pumpFrames(tester, count: 6);
        expect(onboarding.activeMode, OnboardingMode.none);

        await tester.tap(find.byKey(const ValueKey('open_home_page_btn')));
        await _pumpFrames(tester, count: 8);
        expect(find.byKey(const ValueKey('project_home_page')), findsOneWidget);

        // 先处理首次打开主页的延迟教学询问（「暂不需要」）
        if (find.byKey(const ValueKey('deferred_teaching_decline_btn'))
            .evaluate()
            .isNotEmpty) {
          await tester.tap(
            find.byKey(const ValueKey('deferred_teaching_decline_btn')),
          );
          await _pumpFrames(tester, count: 6);
        }

        // 从主页点击「实例教学示例」直接回到画布示例导图并启动导览
        await tester.tap(find.byKey(const ValueKey('home_nav_tutorial')));
        await _pumpFrames(tester, count: 10);
        expect(controller.isActiveProjectTutorial, isTrue);
        expect(onboarding.activeMode, OnboardingMode.productTour);
        expect(find.byKey(const ValueKey('onboarding_tour_card')), findsOneWidget);

        // 跳过后从清单底部打开速查与 AI 接入引导页，再点「开始实战教学」重新进入
        await tester.tap(find.byKey(const ValueKey('onboarding_tour_skip_btn')));
        await _pumpFrames(tester, count: 6);
        await tester.tap(
          find.byKey(const ValueKey('onboarding_checklist_guide_btn')),
        );
        await _pumpFrames(tester, count: 8);
        expect(
          find.byKey(const ValueKey('onboarding_launch_tutorial_btn')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('onboarding_launch_tutorial_btn')),
        );
        await _pumpFrames(tester, count: 10);
        expect(controller.isActiveProjectTutorial, isTrue);
        expect(onboarding.activeMode, OnboardingMode.productTour);

        await tester.pump(const Duration(seconds: 5));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
