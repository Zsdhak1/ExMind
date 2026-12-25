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

/// 5 模式引导系统的内置内容目录（克制短句、无感叹号、零第三方导图提及）。
abstract final class OnboardingCatalog {
  /// Mode 1：4 步产品分区导览。
  static const List<OnboardingTourStep> productTourSteps = <OnboardingTourStep>[
    OnboardingTourStep(
      id: 'tour_canvas',
      anchor: OnboardingAnchorId.canvasWorkspace,
      title: '画布操作',
      description: '这份示例导图可供自由练习，随时可以还原。右键拖动平移画布，滚轮缩放视野。',
      tip: '右键拖动平移 · 滚轮缩放 · 左键框选',
      focusNodeId: TutorialProjectFactory.rootNodeId,
    ),
    OnboardingTourStep(
      id: 'tour_toolbar',
      anchor: OnboardingAnchorId.topCenterToolbar,
      title: '编辑工具栏',
      description: '撤销、新建节点、添加备注与折叠分支集中在此，悬停按钮可查看对应快捷键。',
      tip: 'Tab 新建子节点 · Enter 新建同级',
    ),
    OnboardingTourStep(
      id: 'tour_inspector',
      anchor: OnboardingAnchorId.topRightInspectorToggle,
      title: '样式与详情面板',
      description: '展开右侧面板可调整节点外观、画布结构、长备注、附件与 AI 辅助功能。',
      tip: '编辑时可随时收起，留出更大画布区域',
    ),
    OnboardingTourStep(
      id: 'tour_navigation',
      anchor: OnboardingAnchorId.topLeftHomeButton,
      title: '项目主页',
      description: '点击左上角管理全部项目、星标收藏与回收站。接下来通过 5 个动作熟悉核心编辑。',
      tip: 'Ctrl+H 切换项目主页',
      ctaLabel: '开始练习',
    ),
  ];

  /// Mode 2：5 步单目标交互式实战演练（每步均带对应 Coach Mark 与自动判定）。
  static const List<WalkthroughStep> walkthroughSteps = <WalkthroughStep>[
    WalkthroughStep(
      id: WalkthroughStepIds.addChild,
      checklistItemId: OnboardingChecklistIds.addChild,
      stepNumber: 1,
      title: '新建子节点',
      instruction: '选中高亮节点，按 Tab 或点击顶部「+」添加 1 个子节点。',
      actionHint: '按 Tab 或点击「+」添加子节点',
      targetNodeId: TutorialProjectFactory.nodeAddId,
      anchor: OnboardingAnchorId.topCenterAddChild,
      completionSummary: '已添加子节点。',
      shortcutBadges: <String>['Tab', '+'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_add_child',
        anchor: OnboardingAnchorId.topCenterAddChild,
        title: '新建子节点',
        message: '点击此处或按 Tab 向下扩展分支。',
        targetNodeId: TutorialProjectFactory.nodeAddId,
        placement: CoachMarkPlacement.bottom,
        shortcutHint: 'Tab',
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.editTitle,
      checklistItemId: OnboardingChecklistIds.editTitle,
      stepNumber: 2,
      title: '编辑节点标题',
      instruction: '双击高亮节点（或按 F2）输入新标题，按 Enter 提交。',
      actionHint: '修改标题并按 Enter 提交',
      targetNodeId: TutorialProjectFactory.nodeEditId,
      anchor: OnboardingAnchorId.canvasWorkspace,
      completionSummary: '标题已更新，编辑时按 Ctrl+Enter 可在节点内换行。',
      shortcutBadges: <String>['F2', 'Enter'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_edit_title',
        anchor: OnboardingAnchorId.canvasWorkspace,
        title: '行内编辑',
        message: '双击节点或按 F2 修改标题，Enter 提交。',
        targetNodeId: TutorialProjectFactory.nodeEditId,
        placement: CoachMarkPlacement.bottom,
        shortcutHint: 'F2',
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.taskOrFold,
      checklistItemId: OnboardingChecklistIds.taskOrFold,
      stepNumber: 3,
      title: '勾选任务或折叠分支',
      instruction: '勾选任务节点，或折叠旁边的「折叠与展开分支」。',
      actionHint: '勾选任务节点或折叠子分支',
      targetNodeId: TutorialProjectFactory.nodeTaskId,
      anchor: OnboardingAnchorId.todoFloatingPill,
      completionSummary: '任务进度已同步到左上角待办胶囊。',
      shortcutBadges: <String>['Space'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_task_or_fold',
        anchor: OnboardingAnchorId.todoFloatingPill,
        title: '待办进度',
        message: '勾选任务节点后，此处完成计数实时更新。',
        targetNodeId: TutorialProjectFactory.nodeTaskId,
        placement: CoachMarkPlacement.right,
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.styleNode,
      checklistItemId: OnboardingChecklistIds.styleNode,
      stepNumber: 4,
      title: '调整节点样式',
      instruction: '使用节点上方快捷条修改颜色、形状或文字加粗。',
      actionHint: '修改颜色、形状或加粗',
      targetNodeId: TutorialProjectFactory.nodeStyleId,
      anchor: OnboardingAnchorId.nodeQuickBar,
      completionSummary: '样式已更新，可用 Ctrl+Alt+C / V 复用样式。',
      shortcutBadges: <String>['Ctrl+B'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_style_node',
        anchor: OnboardingAnchorId.nodeQuickBar,
        title: '快捷编辑条',
        message: '可直接切换颜色、外框形状与字体样式。',
        targetNodeId: TutorialProjectFactory.nodeStyleId,
        placement: CoachMarkPlacement.top,
      ),
    ),
    WalkthroughStep(
      id: WalkthroughStepIds.connectOrRelate,
      checklistItemId: OnboardingChecklistIds.connectOrRelate,
      stepNumber: 5,
      title: '连接自由节点',
      instruction: '拖动自由节点左侧连线手柄（或按 Alt+L）连入任意分支，也可添加联系线。',
      actionHint: '将自由节点连入父分支或添加联系线',
      targetNodeId: TutorialProjectFactory.freeOrphanId,
      anchor: OnboardingAnchorId.canvasWorkspace,
      completionSummary: '自由节点已连入结构。',
      shortcutBadges: <String>['Alt+L'],
      coachMark: CoachMarkCue(
        id: 'cm_wt_connect_or_relate',
        anchor: OnboardingAnchorId.canvasWorkspace,
        title: '连线手柄',
        message: '拖出左侧手柄或按 Alt+L 点选目标父节点。',
        targetNodeId: TutorialProjectFactory.freeOrphanId,
        placement: CoachMarkPlacement.bottom,
        shortcutHint: 'Alt+L',
      ),
    ),
  ];

  static const SpotlightLesson _projectHomeChecklistSpotlight = SpotlightLesson(
    id: 'spot_checklist_project_home',
    anchor: OnboardingAnchorId.topLeftHomeButton,
    title: '项目主页',
    description: '点击左上角主页或按 Ctrl+H，集中浏览项目缩略图、星标收藏、文件导入与回收站。',
    keyTip: 'Ctrl+H 可在主页与当前画布之间切换',
    primaryActionLabel: '打开项目主页',
    primaryActionId: 'open_project_home',
    focusNodeId: TutorialProjectFactory.advHomeId,
    completesChecklistItemId: OnboardingChecklistIds.projectHome,
  );

  static const SpotlightLesson _aiHarnessChecklistSpotlight = SpotlightLesson(
    id: 'spot_checklist_ai_harness',
    anchor: OnboardingAnchorId.topRightInspectorToggle,
    title: 'AI 拆解与本地 MCP',
    description: '右侧面板支持节点拆解与对话；在设置中可复制本地 MCP 接入提示词，让外部 Agent 自动回写任务进度。',
    keyTip: '会话绑定节点后，待办状态与执行结论直接显示在卡片下方',
    primaryActionLabel: '打开本地 MCP 设置',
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
      title: '新建子节点',
      subtitle: '按 Tab 或点击顶部「+」',
      walkthroughStepId: WalkthroughStepIds.addChild,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.editTitle,
      phase: OnboardingChecklistPhase.core,
      title: '编辑节点标题',
      subtitle: '双击或按 F2，Enter 提交',
      walkthroughStepId: WalkthroughStepIds.editTitle,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.taskOrFold,
      phase: OnboardingChecklistPhase.core,
      title: '勾选任务或折叠分支',
      subtitle: '待办计数联动与分支收纳',
      walkthroughStepId: WalkthroughStepIds.taskOrFold,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.styleNode,
      phase: OnboardingChecklistPhase.core,
      title: '调整节点样式',
      subtitle: '通过快捷条改色、换形或加粗',
      walkthroughStepId: WalkthroughStepIds.styleNode,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.connectOrRelate,
      phase: OnboardingChecklistPhase.core,
      title: '连接自由节点',
      subtitle: '将独立节点挂载到任意分支',
      walkthroughStepId: WalkthroughStepIds.connectOrRelate,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.projectHome,
      phase: OnboardingChecklistPhase.advanced,
      title: '浏览项目主页',
      subtitle: 'Ctrl+H 管理项目、星标与回收站',
      spotlightLessons: <SpotlightLesson>[_projectHomeChecklistSpotlight],
      deferredFeatureKind: DeferredFeatureKind.projectHome,
    ),
    OnboardingChecklistItem(
      id: OnboardingChecklistIds.aiHarness,
      phase: OnboardingChecklistPhase.advanced,
      title: '了解 AI 与本地 MCP',
      subtitle: '节点拆解与外部 Agent 进度同步',
      spotlightLessons: <SpotlightLesson>[_aiHarnessChecklistSpotlight],
      deferredFeatureKind: DeferredFeatureKind.localMcpHarness,
    ),
  ];

  /// 6 类高阶功能的延迟按需教学说明目录。
  static const Map<DeferredFeatureKind, DeferredFeatureLesson> deferredLessons =
      <DeferredFeatureKind, DeferredFeatureLesson>{
    DeferredFeatureKind.relationshipAndAnnotations: DeferredFeatureLesson(
      kind: DeferredFeatureKind.relationshipAndAnnotations,
      title: '联系线、外框与概要',
      promptQuestion: '首次使用标注工具，是否查看 20 秒操作说明？',
      summary: '联系线连接跨分支节点，外框圈定逻辑区块，概要归拢同级结论。',
      estimatedTime: '约 20 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_rel_1',
          anchor: OnboardingAnchorId.topCenterToolbar,
          title: '插入标注元素',
          description: '在工具栏或右键菜单中，为选中节点添加跨分支联系线、外框或概要。',
          keyTip: '联系线可跨越任意层级建立关联',
        ),
        SpotlightLesson(
          id: 'def_rel_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '调整曲线与标签',
          description: '选中联系线拖动中点手柄调整弧度，起止端点可吸附到卡片四边，双击文字直接编辑。',
          keyTip: '选中连线后按 Delete 可快速移除',
        ),
      ],
    ),
    DeferredFeatureKind.freeLayoutMode: DeferredFeatureLesson(
      kind: DeferredFeatureKind.freeLayoutMode,
      title: '自由拖动模式',
      promptQuestion: '刚切换到自由拖动，是否查看 15 秒模式说明？',
      summary: '自由拖动用于手动微调节点位置，切回自动排版时已固定节点不会弹回。',
      estimatedTime: '约 15 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_free_1',
          anchor: OnboardingAnchorId.bottomLeftLayoutToggle,
          title: '切换排版模式',
          description: '在左下角切换「自动排版」与「自由拖动」，已有节点位置不会被意外打乱。',
          keyTip: '自动排版整理树形结构，自由拖动适合自定义构图',
        ),
        SpotlightLesson(
          id: 'def_free_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '微调与一键归位',
          description: '自由模式下拖动节点即可原地固定，拖动父节点时子分支整体跟随，随时可一键归位。',
          keyTip: '左下角归位按钮可恢复标准树排',
        ),
      ],
    ),
    DeferredFeatureKind.deliverablesHub: DeferredFeatureLesson(
      kind: DeferredFeatureKind.deliverablesHub,
      title: '核心交付物汇总',
      promptQuestion: '首次打开核心交付物，是否查看 20 秒使用说明？',
      summary: '标记为交付物的节点会自动跨项目汇总，并支持生成 STAR 结构摘要。',
      estimatedTime: '约 20 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_deliv_1',
          anchor: OnboardingAnchorId.topRightDeliverablesButton,
          title: '跨项目集中检索',
          description: '所有项目内标星的核心交付物会汇总在此，点击条目可直接跳回原导图节点。',
          keyTip: '适合里程碑复盘与阶段材料整理',
        ),
        SpotlightLesson(
          id: 'def_deliv_2',
          anchor: OnboardingAnchorId.rightInspectorPanel,
          title: '标星与 STAR 总结',
          description: '在节点快捷条、右键菜单或详情页点亮星标，即可在汇总页按模板生成 STAR 草稿。',
          keyTip: '补充备注与自定义属性可提升总结准确度',
        ),
      ],
    ),
    DeferredFeatureKind.localMcpHarness: DeferredFeatureLesson(
      kind: DeferredFeatureKind.localMcpHarness,
      title: '本地 MCP 联动',
      promptQuestion: '首次使用本地 MCP 联动，是否查看 25 秒接入说明？',
      summary: '通过本机回环 MCP 接口，外部编码 Agent 可直接在节点下方同步待办与执行结论。',
      estimatedTime: '约 25 秒',
      completesChecklistItemId: OnboardingChecklistIds.aiHarness,
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_mcp_1',
          anchor: OnboardingAnchorId.topRightInspectorToggle,
          title: '复制客户端接入提示词',
          description: '在设置 → 本地 MCP 中选择客户端并复制提示词，发送给本地 Agent 即可自动配置。',
          keyTip: '仅监听 127.0.0.1 本地回环端口',
        ),
        SpotlightLesson(
          id: 'def_mcp_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '节点状态自动回写',
          description: '外部会话绑定节点后，卡片下方显示实时待办进度，完成后自动勾选并写入备注。',
          keyTip: '点击会话胶囊可跳回对应本地目录',
          completesChecklistItemId: OnboardingChecklistIds.aiHarness,
        ),
      ],
    ),
    DeferredFeatureKind.projectHome: DeferredFeatureLesson(
      kind: DeferredFeatureKind.projectHome,
      title: '项目主页',
      promptQuestion: '首次打开项目主页，是否查看 15 秒使用说明？',
      summary: '集中浏览全部项目缩略图，支持搜索、星标收藏、导入与回收站恢复。',
      estimatedTime: '约 15 秒',
      completesChecklistItemId: OnboardingChecklistIds.projectHome,
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_home_1',
          anchor: OnboardingAnchorId.topLeftHomeButton,
          title: '在主页与画布间切换',
          description: '点击「返回画布」或按 Ctrl+H，随时在项目列表与当前导图间切换。',
          keyTip: '支持按更新时间、名称与节点数排序',
        ),
        SpotlightLesson(
          id: 'def_home_2',
          anchor: OnboardingAnchorId.canvasWorkspace,
          title: '缩略预览与回收站',
          description: '每张卡片实时绘制导图结构预览；删除项目会先移入回收站，可随时还原。',
          keyTip: '侧栏支持筛选星标项目与导入本地文件',
          completesChecklistItemId: OnboardingChecklistIds.projectHome,
        ),
      ],
    ),
    DeferredFeatureKind.multiSheetTabs: DeferredFeatureLesson(
      kind: DeferredFeatureKind.multiSheetTabs,
      title: '多画布标签页',
      promptQuestion: '首次新建子画布，是否查看 15 秒使用说明？',
      summary: '在同一项目文件内管理多张独立导图，按模块或阶段分页组织。',
      estimatedTime: '约 15 秒',
      steps: <SpotlightLesson>[
        SpotlightLesson(
          id: 'def_sheet_1',
          anchor: OnboardingAnchorId.bottomSheetTabs,
          title: '新建与拆分画布',
          description: '点击左下角「+」新增画布，双击标签名重命名，右键分支可拆分为独立子画布。',
          keyTip: '所有画布保存在同一项目文件中',
        ),
        SpotlightLesson(
          id: 'def_sheet_2',
          anchor: OnboardingAnchorId.bottomRightZoomPill,
          title: '缩放与小地图导航',
          description: '每张画布独立保存视图比例，可通过右下角缩放胶囊与小地图快速定位。',
          keyTip: 'Ctrl+0 适应屏幕 · Ctrl+1 复位 100%',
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
