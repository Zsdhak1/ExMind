import 'dart:convert';

import 'tutorial_project_factory.dart';

const Object _onboardingUnset = Object();

/// 5 模式交互式引导系统的当前活跃模式。
enum OnboardingMode {
  /// 未展示阻塞或浮层引导（Checklist 悬浮卡仍可按需展开/收起）。
  none,

  /// Mode 1：产品分区导览（4 步渐进认识工作区核心入口）。
  productTour,

  /// Mode 2：画布实战演练（5 步单目标动手操作 + 实时自动完成判定）。
  interactiveWalkthrough,

  /// Mode 4：功能聚光灯（暗幕挖空高亮单一真实 UI 控件与操作说明）。
  featureSpotlight,

  /// Mode 3：上下文箭头提示（非阻塞指向具体按钮/控件的轻量指引）。
  coachMark,
}

/// 真实 UI 控件锚点枚举（供浮层定位引擎测量屏幕矩形并精准落位）。
enum OnboardingAnchorId {
  /// 画布核心区 / 当前聚焦教学节点。
  canvasWorkspace,

  /// 顶栏左上角主页按钮。
  topLeftHomeButton,

  /// 顶栏居中编辑工具条。
  topCenterToolbar,

  /// 顶栏「新建子节点」按钮。
  topCenterAddChild,

  /// 顶栏右上角检视面板开关。
  topRightInspectorToggle,

  /// 顶栏右上角核心交付物汇总按钮。
  topRightDeliverablesButton,

  /// 顶栏右上角明暗主题切换。
  topRightThemeToggle,

  /// 画布左上角待办胶囊。
  todoFloatingPill,

  /// 左下角自动排版 / 自由拖动切换。
  bottomLeftLayoutToggle,

  /// 左下角多画布标签页。
  bottomSheetTabs,

  /// 右下角缩放与小地图胶囊。
  bottomRightZoomPill,

  /// 右侧样式与详情面板。
  rightInspectorPanel,

  /// 节点上方悬浮快捷编辑栏。
  nodeQuickBar,
}

/// Coach Mark 箭头提示气泡相对于锚点的推荐方位。
enum CoachMarkPlacement {
  auto,
  top,
  bottom,
  left,
  right,
}

/// Mode 5 清单所属阶段。
enum OnboardingChecklistPhase {
  /// 阶段一：核心上手（对应 5 步实战演练，完成自动打勾）。
  core,

  /// 阶段二：进阶探索（按需触发聚光灯或实际体验后完成）。
  advanced,
}

/// 延迟按需教学（Deferred Feature Teaching）涵盖的 6 类高阶功能。
enum DeferredFeatureKind {
  relationshipAndAnnotations,
  freeLayoutMode,
  deliverablesHub,
  localMcpHarness,
  projectHome,
  multiSheetTabs,
}

/// 5 步交互式实战演练的固定步骤 ID。
abstract final class WalkthroughStepIds {
  static const String addChild = 'wt_add_child';
  static const String editTitle = 'wt_edit_title';
  static const String taskOrFold = 'wt_task_or_fold';
  static const String styleNode = 'wt_style_node';
  static const String connectOrRelate = 'wt_connect_or_relate';
}

/// 7 项渐进式清单的固定条目 ID。
abstract final class OnboardingChecklistIds {
  static const String addChild = 'chk_add_child';
  static const String editTitle = 'chk_edit_title';
  static const String taskOrFold = 'chk_task_or_fold';
  static const String styleNode = 'chk_style_node';
  static const String connectOrRelate = 'chk_connect_or_relate';
  static const String projectHome = 'chk_project_home';
  static const String aiHarness = 'chk_ai_harness';
}

/// Mode 1：产品分区导览单步定义。
class OnboardingTourStep {
  const OnboardingTourStep({
    required this.id,
    required this.anchor,
    required this.title,
    required this.description,
    this.tip,
    this.focusNodeId,
    this.ctaLabel,
  });

  final String id;
  final OnboardingAnchorId anchor;
  final String title;
  final String description;
  final String? tip;
  final String? focusNodeId;
  final String? ctaLabel;
}

/// Mode 3：上下文箭头提示定义（不阻断画布操作）。
class CoachMarkCue {
  const CoachMarkCue({
    required this.id,
    required this.anchor,
    required this.title,
    required this.message,
    this.targetNodeId,
    this.placement = CoachMarkPlacement.auto,
    this.shortcutHint,
    this.dismissible = true,
  });

  final String id;
  final OnboardingAnchorId anchor;
  final String title;
  final String message;
  final String? targetNodeId;
  final CoachMarkPlacement placement;
  final String? shortcutHint;
  final bool dismissible;
}

/// Mode 2：单目标画布实战演练步骤定义。
class WalkthroughStep {
  const WalkthroughStep({
    required this.id,
    required this.checklistItemId,
    required this.stepNumber,
    required this.title,
    required this.instruction,
    required this.actionHint,
    required this.targetNodeId,
    required this.anchor,
    required this.completionSummary,
    this.coachMark,
    this.shortcutBadges = const <String>[],
  });

  final String id;
  final String checklistItemId;
  final int stepNumber;
  final String title;
  final String instruction;
  final String actionHint;
  final String targetNodeId;
  final OnboardingAnchorId anchor;
  final String completionSummary;
  final CoachMarkCue? coachMark;
  final List<String> shortcutBadges;
}

/// Mode 4：功能聚光灯单节定义（暗幕挖空聚焦单一真实控件）。
class SpotlightLesson {
  const SpotlightLesson({
    required this.id,
    required this.anchor,
    required this.title,
    required this.description,
    this.keyTip,
    this.primaryActionLabel,
    this.primaryActionId,
    this.focusNodeId,
    this.completesChecklistItemId,
  });

  final String id;
  final OnboardingAnchorId anchor;
  final String title;
  final String description;
  final String? keyTip;
  final String? primaryActionLabel;
  final String? primaryActionId;
  final String? focusNodeId;
  final String? completesChecklistItemId;
}

/// Mode 5：渐进式引导任务清单条目。
class OnboardingChecklistItem {
  const OnboardingChecklistItem({
    required this.id,
    required this.phase,
    required this.title,
    required this.subtitle,
    this.walkthroughStepId,
    this.spotlightLessons = const <SpotlightLesson>[],
    this.deferredFeatureKind,
  });

  final String id;
  final OnboardingChecklistPhase phase;
  final String title;
  final String subtitle;
  final String? walkthroughStepId;
  final List<SpotlightLesson> spotlightLessons;
  final DeferredFeatureKind? deferredFeatureKind;

  bool get isWalkthroughTask => walkthroughStepId != null;
  SpotlightLesson? get primarySpotlight =>
      spotlightLessons.isEmpty ? null : spotlightLessons.first;
}

/// 延迟按需教学（首次触发高阶功能时先礼貌询问，再进入 1~2 步聚光灯小课堂）。
class DeferredFeatureLesson {
  const DeferredFeatureLesson({
    required this.kind,
    required this.title,
    required this.promptQuestion,
    required this.summary,
    required this.estimatedTime,
    required this.steps,
    this.coachMark,
    this.completesChecklistItemId,
  });

  final DeferredFeatureKind kind;
  final String title;
  final String promptQuestion;
  final String summary;
  final String estimatedTime;
  final List<SpotlightLesson> steps;
  final CoachMarkCue? coachMark;
  final String? completesChecklistItemId;
}

/// 引导引擎的持久化快照模型（序列化至 SharedPreferences `'exmind.onboarding.v2.state'`）。
class OnboardingPersistedState {
  OnboardingPersistedState({
    this.hasStartedFirstRun = false,
    this.tourCompleted = false,
    Set<String> completedWalkthroughIds = const <String>{},
    Set<String> completedChecklistIds = const <String>{},
    Set<String> deferredPromptedKinds = const <String>{},
    Set<String> deferredCompletedKinds = const <String>{},
    this.neverAskDeferredFeatures = false,
    this.checklistExpanded = true,
    this.checklistVisible = false,
    this.pausedWalkthroughIndex,
  })  : completedWalkthroughIds = Set<String>.unmodifiable(
          completedWalkthroughIds,
        ),
        completedChecklistIds = Set<String>.unmodifiable(completedChecklistIds),
        deferredPromptedKinds = Set<String>.unmodifiable(deferredPromptedKinds),
        deferredCompletedKinds = Set<String>.unmodifiable(
          deferredCompletedKinds,
        );

  final bool hasStartedFirstRun;
  final bool tourCompleted;
  final Set<String> completedWalkthroughIds;
  final Set<String> completedChecklistIds;
  final Set<String> deferredPromptedKinds;
  final Set<String> deferredCompletedKinds;
  final bool neverAskDeferredFeatures;
  final bool checklistExpanded;
  final bool checklistVisible;
  final int? pausedWalkthroughIndex;

  OnboardingPersistedState copyWith({
    bool? hasStartedFirstRun,
    bool? tourCompleted,
    Set<String>? completedWalkthroughIds,
    Set<String>? completedChecklistIds,
    Set<String>? deferredPromptedKinds,
    Set<String>? deferredCompletedKinds,
    bool? neverAskDeferredFeatures,
    bool? checklistExpanded,
    bool? checklistVisible,
    Object? pausedWalkthroughIndex = _onboardingUnset,
  }) {
    return OnboardingPersistedState(
      hasStartedFirstRun: hasStartedFirstRun ?? this.hasStartedFirstRun,
      tourCompleted: tourCompleted ?? this.tourCompleted,
      completedWalkthroughIds:
          completedWalkthroughIds ?? this.completedWalkthroughIds,
      completedChecklistIds:
          completedChecklistIds ?? this.completedChecklistIds,
      deferredPromptedKinds:
          deferredPromptedKinds ?? this.deferredPromptedKinds,
      deferredCompletedKinds:
          deferredCompletedKinds ?? this.deferredCompletedKinds,
      neverAskDeferredFeatures:
          neverAskDeferredFeatures ?? this.neverAskDeferredFeatures,
      checklistExpanded: checklistExpanded ?? this.checklistExpanded,
      checklistVisible: checklistVisible ?? this.checklistVisible,
      pausedWalkthroughIndex: identical(
        pausedWalkthroughIndex,
        _onboardingUnset,
      )
          ? this.pausedWalkthroughIndex
          : pausedWalkthroughIndex as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'hasStartedFirstRun': hasStartedFirstRun,
      'tourCompleted': tourCompleted,
      'completedWalkthroughIds': completedWalkthroughIds.toList(),
      'completedChecklistIds': completedChecklistIds.toList(),
      'deferredPromptedKinds': deferredPromptedKinds.toList(),
      'deferredCompletedKinds': deferredCompletedKinds.toList(),
      'neverAskDeferredFeatures': neverAskDeferredFeatures,
      'checklistExpanded': checklistExpanded,
      'checklistVisible': checklistVisible,
      'pausedWalkthroughIndex': pausedWalkthroughIndex,
    };
  }

  String encodeJson() => jsonEncode(toJson());

  factory OnboardingPersistedState.fromJson(Map<String, dynamic> json) {
    Set<String> readStringSet(String key) {
      final raw = json[key];
      if (raw is! List<dynamic>) return const <String>{};
      return raw.whereType<String>().toSet();
    }

    final rawPaused = json['pausedWalkthroughIndex'];
    return OnboardingPersistedState(
      hasStartedFirstRun: json['hasStartedFirstRun'] as bool? ?? false,
      tourCompleted: json['tourCompleted'] as bool? ?? false,
      completedWalkthroughIds: readStringSet('completedWalkthroughIds'),
      completedChecklistIds: readStringSet('completedChecklistIds'),
      deferredPromptedKinds: readStringSet('deferredPromptedKinds'),
      deferredCompletedKinds: readStringSet('deferredCompletedKinds'),
      neverAskDeferredFeatures:
          json['neverAskDeferredFeatures'] as bool? ?? false,
      checklistExpanded: json['checklistExpanded'] as bool? ?? true,
      checklistVisible: json['checklistVisible'] as bool? ?? false,
      pausedWalkthroughIndex: rawPaused is num ? rawPaused.toInt() : null,
    );
  }

  static OnboardingPersistedState decodeJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return OnboardingPersistedState();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return OnboardingPersistedState.fromJson(decoded);
      }
    } catch (_) {
      // 忽略损坏的本地持久化字符串，安全回退默认状态。
    }
    return OnboardingPersistedState();
  }
}

/// 5 模式引导系统的内置内容目录（全量中文去痕文案，零第三方导图提及）。
abstract final class OnboardingCatalog {
  /// Mode 1：4 步产品分区导览。
  static const List<OnboardingTourStep> productTourSteps = <OnboardingTourStep>[
    OnboardingTourStep(
      id: 'tour_canvas',
      anchor: OnboardingAnchorId.canvasWorkspace,
      title: '欢迎来到 ExMind 无限画布',
      description: '这是一份可随时重置的交互式示例导图。右键拖动平移画布、滚轮平滑缩放，接下来你将直接在这里边看边练。',
      tip: '右键拖动平移 · 滚轮缩放 · 左键框选多节点',
      focusNodeId: TutorialProjectFactory.rootNodeId,
    ),
    OnboardingTourStep(
      id: 'tour_toolbar',
      anchor: OnboardingAnchorId.topCenterToolbar,
      title: '高频编辑工具栏',
      description: '撤销重做、新增子节点或同级节点、添加备注与折叠分支都在顶部居中排列，触手可及。',
      tip: '悬停任意工具按钮即可查看对应快捷键',
    ),
    OnboardingTourStep(
      id: 'tour_inspector',
      anchor: OnboardingAnchorId.topRightInspectorToggle,
      title: '右侧样式与详情检视器',
      description: '点击右上角随时展开检视面板，精调节点样式与画布结构、书写长备注、挂载附件或发起 AI 协作。',
      tip: '专注构思时可随时收起，留出更宽广的画布视野',
    ),
    OnboardingTourStep(
      id: 'tour_navigation',
      anchor: OnboardingAnchorId.topLeftHomeButton,
      title: '统一项目主页与多画布',
      description: '点击左上角主页即可管理全部项目、收藏标星与回收站；准备好了就立刻进入 5 步实战演练！',
      tip: '快捷键 Ctrl+H 随时切换项目主页',
      ctaLabel: '进入 5 步实战',
    ),
  ];

  /// Mode 2：5 步单目标交互式实战演练（每步均带对应 Coach Mark 与自动判定）。
  static const List<WalkthroughStep> walkthroughSteps = <WalkthroughStep>[
    WalkthroughStep(
      id: WalkthroughStepIds.addChild,
      checklistItemId: OnboardingChecklistIds.addChild,
      stepNumber: 1,
      title: '添加第一个子节点',
      instruction: '选中「试试按 Tab 或点 + 为我添加子节点」，按 Tab 键或点击顶部工具栏「+」新建 1 个子节点。',
      actionHint: '按 Tab 或点击「+」添加子节点',
      targetNodeId: TutorialProjectFactory.nodeAddId,
      anchor: OnboardingAnchorId.topCenterAddChild,
      completionSummary: '太棒了！你已学会快速向下发散分支。',
      shortcutBadges: <String>['Tab', '+'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_add_child',
        anchor: OnboardingAnchorId.topCenterAddChild,
        title: '新建子节点入口',
        message: '选中练习节点后点击这里，或直接按 Tab 键即可新增子节点。',
        targetNodeId: TutorialProjectFactory.nodeAddId,
        placement: CoachMarkPlacement.bottom,
        shortcutHint: 'Tab',
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.editTitle,
      checklistItemId: OnboardingChecklistIds.editTitle,
      stepNumber: 2,
      title: '双击编辑节点标题',
      instruction: '双击「双击我（或按 F2）改成任意标题」（或选中后按 F2），输入任意内容并按 Enter 提交。',
      actionHint: '修改标题后按 Enter 完成提交',
      targetNodeId: TutorialProjectFactory.nodeEditId,
      anchor: OnboardingAnchorId.canvasWorkspace,
      completionSummary: '标题已保存！编辑时按 Ctrl+Enter 还能在节点内换行。',
      shortcutBadges: <String>['F2', 'Enter'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_edit_title',
        anchor: OnboardingAnchorId.canvasWorkspace,
        title: '行内编辑标题',
        message: '双击高亮节点或按 F2 改成任意标题，按 Enter 确认提交。',
        targetNodeId: TutorialProjectFactory.nodeEditId,
        placement: CoachMarkPlacement.bottom,
        shortcutHint: 'F2 / Enter',
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.taskOrFold,
      checklistItemId: OnboardingChecklistIds.taskOrFold,
      stepNumber: 3,
      title: '勾选任务或折叠分支',
      instruction: '点击任务节点的勾选框完成首个任务，观察左上角待办进度同步更新（或试试折叠旁边的子分支）。',
      actionHint: '勾选任务节点，或折叠任意练习分支',
      targetNodeId: TutorialProjectFactory.nodeTaskId,
      anchor: OnboardingAnchorId.todoFloatingPill,
      completionSummary: '任务与分支管理已掌握！左上角待办胶囊会实时汇总整图进度。',
      shortcutBadges: <String>['Space'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_task_or_fold',
        anchor: OnboardingAnchorId.todoFloatingPill,
        title: '实时待办进度',
        message: '勾选练习任务节点后，这里的完成进度会自动同步变化。',
        targetNodeId: TutorialProjectFactory.nodeTaskId,
        placement: CoachMarkPlacement.right,
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.styleNode,
      checklistItemId: OnboardingChecklistIds.styleNode,
      stepNumber: 4,
      title: '给节点换个颜色或形状',
      instruction: '选中「选中我，用上方快捷条换个颜色或形状」，通过上方悬浮快捷条或右侧检视器换色、改形或加粗。',
      actionHint: '修改节点颜色、外框形状或字体加粗',
      targetNodeId: TutorialProjectFactory.nodeStyleId,
      anchor: OnboardingAnchorId.nodeQuickBar,
      completionSummary: '视觉表达很清晰！你也可以用格式刷把样式一键复制到其他节点。',
      shortcutBadges: <String>['Ctrl+B'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_style_node',
        anchor: OnboardingAnchorId.nodeQuickBar,
        title: '节点悬浮快捷条',
        message: '选中节点后上方会出现快捷条，一键换色、改形状或切换加粗。',
        targetNodeId: TutorialProjectFactory.nodeStyleId,
        placement: CoachMarkPlacement.top,
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.connectOrRelate,
      checklistItemId: OnboardingChecklistIds.connectOrRelate,
      stepNumber: 5,
      title: '连接自由节点或添加联系线',
      instruction: '选中画布上的独立自由节点，拖动左侧连线手柄（或按 Alt+L）连到任意分支，也可在任意两节点间画一条联系线。',
      actionHint: '连接自由节点到任意父节点，或添加一条联系线',
      targetNodeId: TutorialProjectFactory.freeOrphanId,
      anchor: OnboardingAnchorId.canvasWorkspace,
      completionSummary: '自由灵感已成功归入结构！随时可在任意节点间建立连接。',
      shortcutBadges: <String>['Alt+L'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_connect_or_relate',
        anchor: OnboardingAnchorId.canvasWorkspace,
        title: '自由节点快速连线',
        message: '选中自由节点后拖动左侧连线手柄，或按 Alt+L 点选目标分支即可建立正式连线。',
        targetNodeId: TutorialProjectFactory.freeOrphanId,
        placement: CoachMarkPlacement.bottom,
        shortcutHint: 'Alt+L',
      ),
    ),
  ];

  static const SpotlightLesson _projectHomeChecklistSpotlight = SpotlightLesson(
    id: 'spot_checklist_project_home',
    anchor: OnboardingAnchorId.topLeftHomeButton,
    title: '打开统一项目主页',
    description: '点击左上角主页按钮或按 Ctrl+H，即可纵览全部项目缩略图、收藏星标、导入导图与安全回收站。',
    keyTip: '快捷键 Ctrl+H 可随时在项目主页与当前画布之间往返',
    primaryActionLabel: '立即打开项目主页',
    primaryActionId: 'open_project_home',
    focusNodeId: TutorialProjectFactory.advHomeId,
    completesChecklistItemId: OnboardingChecklistIds.projectHome,
  );

  static const SpotlightLesson _aiHarnessChecklistSpotlight = SpotlightLesson(
    id: 'spot_checklist_ai_harness',
    anchor: OnboardingAnchorId.topRightInspectorToggle,
    title: '体验 AI 协作与本地 Harness 联动',
    description: '在右侧检视器中可直接对节点发起 AI 拆解与对话；在设置中还能一键复制本地 MCP 接入提示词，让外部 Agent 自动回传进度。',
    keyTip: '外部 Agent 绑定节点后，任务进度与执行结论会实时同步到画布',
    primaryActionLabel: '查看 AI 与本地接入',
    primaryActionId: 'open_ai_harness_setup',
    focusNodeId: TutorialProjectFactory.advAiId,
    completesChecklistItemId: OnboardingChecklistIds.aiHarness,
  );

  /// Mode 5：7 项渐进式清单（5 项核心上手 + 2 项进阶探索）。
  static const List<OnboardingChecklistItem> checklistItems =
      <OnboardingChecklistItem>[
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.addChild,
      phase: OnboardingChecklistPhase.core,
      title: '新建第一个子节点',
      subtitle: '选中练习节点后按 Tab 或点击「+」',
      walkthroughStepId: WalkthroughStepIds.addChild,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.editTitle,
      phase: OnboardingChecklistPhase.core,
      title: '编辑并提交节点标题',
      subtitle: '双击或按 F2 改名，按 Enter 保存',
      walkthroughStepId: WalkthroughStepIds.editTitle,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.taskOrFold,
      phase: OnboardingChecklistPhase.core,
      title: '勾选任务或折叠分支',
      subtitle: '体验待办进度联动与分支收纳',
      walkthroughStepId: WalkthroughStepIds.taskOrFold,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.styleNode,
      phase: OnboardingChecklistPhase.core,
      title: '自定义节点视觉样式',
      subtitle: '通过悬浮快捷条或检视器换色、改形或加粗',
      walkthroughStepId: WalkthroughStepIds.styleNode,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.connectOrRelate,
      phase: OnboardingChecklistPhase.core,
      title: '连接自由节点或添加联系线',
      subtitle: '把自由灵感收归分支或跨分支建立关联',
      walkthroughStepId: WalkthroughStepIds.connectOrRelate,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.projectHome,
      phase: OnboardingChecklistPhase.advanced,
      title: '打开统一项目主页（Ctrl+H）',
      subtitle: '管理全部项目、星标收藏与回收站',
      spotlightLessons: <SpotlightLesson>[_projectHomeChecklistSpotlight],
      deferredFeatureKind: DeferredFeatureKind.projectHome,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.aiHarness,
      phase: OnboardingChecklistPhase.advanced,
      title: '体验 AI 拆解与本地 Harness 接入',
      subtitle: '探索内置 AI 助手与本地 MCP 进度自举',
      spotlightLessons: <SpotlightLesson>[_aiHarnessChecklistSpotlight],
      deferredFeatureKind: DeferredFeatureKind.localMcpHarness,
    ),
  ];

  /// 6 类高阶功能的延迟按需教学小课堂目录。
  static const Map<DeferredFeatureKind, DeferredFeatureLesson> deferredLessons =
      <DeferredFeatureKind, DeferredFeatureLesson>{
    DeferredFeatureKind.relationshipAndAnnotations: DeferredFeatureLesson(
      kind: DeferredFeatureKind.relationshipAndAnnotations,
      title: '联系线、外框与概要标注',
      promptQuestion: '首次使用高级标注功能，是否花 20 秒了解联系线、外框与概要的实用技巧？',
      summary: '跨分支连线表达关联，外框圈定逻辑区块，概要收束同级结论。',
      estimatedTime: '约 20 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_rel_1',
          anchor: OnboardingAnchorId.topCenterToolbar,
          title: '一键插入跨分支标注',
          description: '通过顶部工具栏或右键菜单，可随时为节点添加跨分支联系线、外框分组或花括号概要。',
          keyTip: '联系线支持跨任意分支建立因果或依赖关系',
        ),
        SpotlightLesson(
          id: 'def_rel_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '拖拽调节弧度与标注文字',
          description: '选中联系线后拖动中点控制柄即可微调曲线弧度，双击连线或外框标签可随时改写说明文字。',
          keyTip: '连线起止端点也可直接吸附到卡片四边任意位置',
        ),
      ],
    ),
    DeferredFeatureKind.freeLayoutMode: DeferredFeatureLesson(
      kind: DeferredFeatureKind.freeLayoutMode,
      title: '自动排版与自由拖动双模式',
      promptQuestion: '刚切换到自由拖动模式，是否花 15 秒了解双模式切换与一键归位？',
      summary: '自由拖动可精细微调节点位置且连线实时跟随，随时可一键恢复整齐树排。',
      estimatedTime: '约 15 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_free_1',
          anchor: OnboardingAnchorId.bottomLeftLayoutToggle,
          title: '双模式随时无缝切换',
          description: '在左下角可在「自动排版」与「自由拖动」之间自由切换，切换工具模式不会破坏已有节点的位置。',
          keyTip: '自动排版适合快速理清层级，自由拖动适合演示构图',
        ),
        SpotlightLesson(
          id: 'def_free_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '微调定位与一键归位',
          description: '自由拖动模式下直接拖移任意节点即可原地定格，右键节点或画布可随时一键归位回自动树排。',
          keyTip: '拖动父节点时整棵子分支会保持相对位置整体跟随',
        ),
      ],
    ),
    DeferredFeatureKind.deliverablesHub: DeferredFeatureLesson(
      kind: DeferredFeatureKind.deliverablesHub,
      title: '核心交付物汇总与 STAR 总结',
      promptQuestion: '首次进入核心交付物中心，是否花 20 秒了解跨项目成果归档与 AI 总结？',
      summary: '给关键节点点亮星标即可自动汇总到成果中心，一键生成汇报或复盘草稿。',
      estimatedTime: '约 20 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_deliv_1',
          anchor: OnboardingAnchorId.topRightDeliverablesButton,
          title: '跨项目关键成果一处汇总',
          description: '全部项目中标记为「核心交付物」的节点都会自动汇聚在这里，支持按项目检索并直达原节点。',
          keyTip: '非常适合周报汇总、里程碑复盘与绩效材料整理',
        ),
        SpotlightLesson(
          id: 'def_deliv_2',
          anchor: OnboardingAnchorId.rightInspectorPanel,
          title: '标星交付物并生成 AI STAR 总结',
          description: '在节点右键菜单或右侧详情面板勾选「核心交付物」，即可在汇总中心一键提炼结构化 STAR 摘要。',
          keyTip: '给节点补充备注与附件后，AI 总结质量会更扎实',
        ),
      ],
    ),
    DeferredFeatureKind.localMcpHarness: DeferredFeatureLesson(
      kind: DeferredFeatureKind.localMcpHarness,
      title: '本地 MCP 与外部 Agent 实时联动',
      promptQuestion: '首次接触本地 MCP / Harness 联动，是否花 25 秒了解如何让外部 Agent 自动回写进度？',
      summary: '内置本地 MCP 服务，让外部 AI Agent 直接在导图节点下方同步待办清单与执行结论。',
      estimatedTime: '约 25 秒',
      completesChecklistItemId: OnboardingChecklistIds.aiHarness,
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_mcp_1',
          anchor: OnboardingAnchorId.topRightInspectorToggle,
          title: '一键复制专属 Agent 接入提示词',
          description: '打开设置或检视器中的本地协作入口，复制为 Antigravity、Claude Code、Codex 等客户端定制的接入指令即可自动配置。',
          keyTip: '桌面端启动后默认在本地回环地址提供安全 MCP 接口',
        ),
        SpotlightLesson(
          id: 'def_mcp_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '画布实时观察待办胶囊与一键跳回',
          description: '外部会话绑定节点后，卡片下方会显示实时进度胶囊；任务完成后自动勾选节点并追加结论到备注。',
          keyTip: '点击节点上的会话胶囊还能直接跳回本地工作目录或会话现场',
          completesChecklistItemId: OnboardingChecklistIds.aiHarness,
        ),
      ],
    ),
    DeferredFeatureKind.projectHome: DeferredFeatureLesson(
      kind: DeferredFeatureKind.projectHome,
      title: '统一项目主页与安全回收站',
      promptQuestion: '首次打开统一项目主页，是否花 15 秒了解项目筛选、星标收藏与回收站保护？',
      summary: '在一处管理全部导图缩略图、星标收藏、多格式导入与软删除恢复。',
      estimatedTime: '约 15 秒',
      completesChecklistItemId: OnboardingChecklistIds.projectHome,
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_home_1',
          anchor: OnboardingAnchorId.topLeftHomeButton,
          title: '随时往返项目主页（Ctrl+H）',
          description: '点击左上角主页按钮或按 Ctrl+H，即可在当前导图画布与全部项目视图之间顺滑切换。',
          keyTip: '支持按最近更新、星标收藏与关键字快速定位目标项目',
        ),
        SpotlightLesson(
          id: 'def_home_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '矢量缩略图预览与防误删回收站',
          description: '每张项目卡片都实时呈现导图缩略结构，支持一键复制副本与多格式导图 / Markdown 导入；删除项目会先移入回收站。',
          keyTip: '回收站内的项目随时可一键还原，避免意外丢失工作成果',
          completesChecklistItemId: OnboardingChecklistIds.projectHome,
        ),
      ],
    ),
    DeferredFeatureKind.multiSheetTabs: DeferredFeatureLesson(
      kind: DeferredFeatureKind.multiSheetTabs,
      title: '同项目多画布标签页',
      promptQuestion: '首次使用多画布标签页，是否花 15 秒了解如何在同一项目内管理多张导图？',
      summary: '在一个项目文件内拆分多张独立画布，按模块、阶段或视角清晰归类。',
      estimatedTime: '约 15 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_sheet_1',
          anchor: OnboardingAnchorId.bottomSheetTabs,
          title: '左下角新建、切换与拆分画布',
          description: '点击左下角「+」新建独立画布，双击标签名即可重命名；右键任意分支还能一键拆分为新画布。',
          keyTip: '单文件打包保存全部画布，项目共享与备份更省心',
        ),
        SpotlightLesson(
          id: 'def_sheet_2',
          anchor: OnboardingAnchorId.bottomRightZoomPill,
          title: '每张画布独立缩放与小地图导航',
          description: '切换画布后可通过右下角缩放胶囊与小地图迅速居中全局，再大的结构也能一眼掌控。',
          keyTip: '点击百分比可快速复位 100% 视图或自适应全图',
        ),
      ],
    ),
  };

  /// 按步骤 ID 查找实战步骤。
  static WalkthroughStep? walkthroughStepById(String stepId) {
    for (final step in walkthroughSteps) {
      if (step.id == stepId) return step;
    }
    return null;
  }

  /// 返回实战步骤在列表中的索引（找不到返回 -1）。
  static int walkthroughIndexById(String stepId) {
    for (var i = 0; i < walkthroughSteps.length; i++) {
      if (walkthroughSteps[i].id == stepId) return i;
    }
    return -1;
  }

  /// 按条目 ID（或关联的实战步骤 ID）查找清单条目。
  static OnboardingChecklistItem? checklistItemById(String itemOrStepId) {
    for (final item in checklistItems) {
      if (item.id == itemOrStepId || item.walkthroughStepId == itemOrStepId) {
        return item;
      }
    }
    return null;
  }

  /// 获取指定延迟功能的小课堂定义。
  static DeferredFeatureLesson deferredLessonFor(DeferredFeatureKind kind) {
    return deferredLessons[kind]!;
  }
}
