import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/onboarding_state.dart';
import '../models/tutorial_project_factory.dart';
import 'mind_map_controller.dart';

class _WalkthroughStepBaseline {
  const _WalkthroughStepBaseline({
    required this.addNodeChildCount,
    required this.editNodeInitialTitle,
    required this.styleNodeInitialStyle,
    required this.styleNodeInitialTitle,
    required this.relationshipCount,
  });

  final int addNodeChildCount;
  final String editNodeInitialTitle;
  final NodeStyle styleNodeInitialStyle;
  final String styleNodeInitialTitle;
  final int relationshipCount;
}

/// 5 模式交互式新手引导与延迟按需教学统一状态机。
///
/// 协调：
/// 1. Product Tour（4 步分区导览）
/// 2. Interactive Walkthrough（5 步画布实战 + 自动完成检测）
/// 3. Coach Marks（上下文箭头提示）
/// 4. Feature Spotlight（暗幕挖空聚焦单一真实控件）
/// 5. Checklist（7 项渐进式清单 + 断点持久化）
/// 以及 6 类高阶功能的 Deferred Feature Teaching（首次使用礼貌询问后开启小课堂）。
class OnboardingController extends ChangeNotifier {
  OnboardingController({
    required this.mindMapController,
    this.persist = true,
  }) {
    mindMapController.addListener(_onMindMapChanged);
  }

  static const String prefsStorageKey = 'exmind.onboarding.v2.state';

  final MindMapController mindMapController;
  final bool persist;

  SharedPreferences? _prefs;
  Future<void>? _pendingPersist;
  OnboardingPersistedState _persisted = OnboardingPersistedState();

  bool _initialized = false;
  bool _disposed = false;
  bool _isEvaluatingWalkthrough = false;

  OnboardingMode _activeMode = OnboardingMode.none;
  int _tourStepIndex = 0;
  int _walkthroughStepIndex = 0;
  _WalkthroughStepBaseline? _stepBaseline;

  CoachMarkCue? _standaloneCoachMark;
  bool _walkthroughCoachMarkDismissed = false;

  List<SpotlightLesson> _spotlightQueue = const <SpotlightLesson>[];
  int _spotlightStepIndex = 0;
  DeferredFeatureKind? _activeSpotlightDeferredKind;

  DeferredFeatureKind? _pendingDeferredPrompt;
  bool _walkthroughCelebrationVisible = false;

  String? _lastCompletionToast;
  int _completionToastRevision = 0;

  // ── 持久化状态只读视图 ──

  bool get isInitialized => _initialized;
  bool get hasStartedFirstRun => _persisted.hasStartedFirstRun;
  bool get tourCompleted => _persisted.tourCompleted;
  Set<String> get completedWalkthroughIds => _persisted.completedWalkthroughIds;
  Set<String> get completedChecklistIds => _persisted.completedChecklistIds;
  Set<String> get deferredPromptedKinds => _persisted.deferredPromptedKinds;
  Set<String> get deferredCompletedKinds => _persisted.deferredCompletedKinds;
  bool get neverAskDeferredFeatures => _persisted.neverAskDeferredFeatures;
  bool get checklistExpanded => _persisted.checklistExpanded;
  bool get checklistVisible => _persisted.checklistVisible;
  int? get pausedWalkthroughIndex => _persisted.pausedWalkthroughIndex;

  // ── 运行时状态只读视图 ──

  OnboardingMode get activeMode => _activeMode;
  bool get isActive => _activeMode != OnboardingMode.none;

  List<OnboardingTourStep> get tourSteps => OnboardingCatalog.productTourSteps;
  int get tourStepIndex => _tourStepIndex;
  OnboardingTourStep? get currentTourStep =>
      _activeMode == OnboardingMode.productTour
          ? tourSteps[_tourStepIndex]
          : null;

  List<WalkthroughStep> get walkthroughSteps =>
      OnboardingCatalog.walkthroughSteps;
  int get walkthroughStepIndex => _walkthroughStepIndex;
  WalkthroughStep? get currentWalkthroughStep =>
      _activeMode == OnboardingMode.interactiveWalkthrough
          ? walkthroughSteps[_walkthroughStepIndex]
          : null;

  bool get isAllWalkthroughCompleted => walkthroughSteps.every(
        (step) => _persisted.completedWalkthroughIds.contains(step.id),
      );

  bool get hasPausedWalkthrough =>
      _activeMode != OnboardingMode.interactiveWalkthrough &&
      _persisted.pausedWalkthroughIndex != null &&
      !isAllWalkthroughCompleted;

  bool get walkthroughCelebrationVisible => _walkthroughCelebrationVisible;

  /// 当前需要展示的 Coach Mark（独立调用优先，其次为当前实战步骤自带的上下文箭头提示）。
  CoachMarkCue? get activeCoachMark {
    if (_standaloneCoachMark != null) return _standaloneCoachMark;
    if (_activeMode == OnboardingMode.interactiveWalkthrough &&
        !_walkthroughCoachMarkDismissed) {
      return currentWalkthroughStep?.coachMark;
    }
    return null;
  }

  List<SpotlightLesson> get spotlightLessons => _spotlightQueue;
  int get spotlightStepIndex => _spotlightStepIndex;
  SpotlightLesson? get currentSpotlightLesson =>
      _activeMode == OnboardingMode.featureSpotlight &&
              _spotlightStepIndex >= 0 &&
              _spotlightStepIndex < _spotlightQueue.length
          ? _spotlightQueue[_spotlightStepIndex]
          : null;
  DeferredFeatureKind? get activeSpotlightDeferredKind =>
      _activeSpotlightDeferredKind;

  List<OnboardingChecklistItem> get checklistItems =>
      OnboardingCatalog.checklistItems;
  int get totalChecklistCount => checklistItems.length;
  int get completedChecklistCount => checklistItems
      .where((item) => isChecklistItemCompleted(item.id))
      .length;
  double get checklistProgress => totalChecklistCount == 0
      ? 0.0
      : completedChecklistCount / totalChecklistCount;
  bool get isAllChecklistCompleted =>
      completedChecklistCount >= totalChecklistCount;

  DeferredFeatureKind? get pendingDeferredPrompt => _pendingDeferredPrompt;
  DeferredFeatureLesson? get pendingDeferredLesson =>
      _pendingDeferredPrompt == null
          ? null
          : OnboardingCatalog.deferredLessonFor(_pendingDeferredPrompt!);

  String? get lastCompletionToast => _lastCompletionToast;
  int get completionToastRevision => _completionToastRevision;

  /// 当前引导步骤关联的教学节点 ID（供画布平滑居中与脉冲高亮）。
  String? get activeFocusNodeId {
    switch (_activeMode) {
      case OnboardingMode.productTour:
        return currentTourStep?.focusNodeId;
      case OnboardingMode.interactiveWalkthrough:
        return currentWalkthroughStep?.targetNodeId;
      case OnboardingMode.featureSpotlight:
        return currentSpotlightLesson?.focusNodeId;
      case OnboardingMode.coachMark:
        return activeCoachMark?.targetNodeId;
      case OnboardingMode.none:
        return null;
    }
  }

  /// 当前引导步骤聚焦的真实 UI 控件锚点。
  OnboardingAnchorId? get activeAnchorId {
    switch (_activeMode) {
      case OnboardingMode.productTour:
        return currentTourStep?.anchor;
      case OnboardingMode.interactiveWalkthrough:
        return currentWalkthroughStep?.anchor;
      case OnboardingMode.featureSpotlight:
        return currentSpotlightLesson?.anchor;
      case OnboardingMode.coachMark:
        return activeCoachMark?.anchor;
      case OnboardingMode.none:
        return null;
    }
  }

  bool isWalkthroughStepCompleted(String stepId) =>
      _persisted.completedWalkthroughIds.contains(stepId);

  bool isChecklistItemCompleted(String itemId) {
    final item = OnboardingCatalog.checklistItemById(itemId);
    if (item == null) {
      return _persisted.completedChecklistIds.contains(itemId);
    }
    if (_persisted.completedChecklistIds.contains(item.id)) return true;
    final wtId = item.walkthroughStepId;
    return wtId != null && _persisted.completedWalkthroughIds.contains(wtId);
  }

  // ── 生命周期与持久化 ──

  /// 从本地 `SharedPreferences` 读取持久化引导进度。
  Future<void> initialize() async {
    if (persist) {
      try {
        _prefs = await SharedPreferences.getInstance();
        final raw = _prefs?.getString(prefsStorageKey);
        var loaded = OnboardingPersistedState.decodeJson(raw);

        // 归一化 completedChecklistIds 与 completedWalkthroughIds 的双向同步
        final syncedChecklist = Set<String>.from(loaded.completedChecklistIds);
        final syncedWalkthrough =
            Set<String>.from(loaded.completedWalkthroughIds);
        for (final step in walkthroughSteps) {
          if (syncedWalkthrough.contains(step.id)) {
            syncedChecklist.add(step.checklistItemId);
          } else if (syncedChecklist.contains(step.checklistItemId)) {
            syncedWalkthrough.add(step.id);
          }
        }

        final allWtDone = walkthroughSteps.every(
          (step) => syncedWalkthrough.contains(step.id),
        );
        int? normalizedPaused = loaded.pausedWalkthroughIndex;
        if (allWtDone) {
          normalizedPaused = null;
        } else if (normalizedPaused != null) {
          normalizedPaused =
              normalizedPaused.clamp(0, walkthroughSteps.length - 1);
        }

        loaded = loaded.copyWith(
          completedWalkthroughIds: syncedWalkthrough,
          completedChecklistIds: syncedChecklist,
          pausedWalkthroughIndex: normalizedPaused,
        );
        _persisted = loaded;
      } catch (_) {
        // 读取异常时保持干净默认状态，不阻断应用启动。
      }
    }
    _initialized = true;
    _safeNotify();
  }

  /// 等待最近一次异步持久化写盘完成（便于测试与退出前刷盘）。
  Future<void> flushPersistence() async {
    final pending = _pendingPersist;
    if (pending != null) {
      await pending;
    }
  }

  void _updatePersisted(
    OnboardingPersistedState next, {
    bool notify = true,
  }) {
    _persisted = next;
    _schedulePersist();
    if (notify) {
      _safeNotify();
    }
  }

  void _schedulePersist() {
    if (!persist) return;
    final encoded = _persisted.encodeJson();
    final future = _writePersistedRaw(encoded);
    _pendingPersist = future;
    unawaited(future);
  }

  Future<void> _writePersistedRaw(String encoded) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      await prefs.setString(prefsStorageKey, encoded);
    } catch (_) {
      // 忽略偏好写入异常，不影响交互流程。
    }
  }

  // ── 顶层引导入口 ──

  /// 打开或重置教学示例项目，并进入产品导览或直接开始 5 步实战演练。
  Future<void> startTutorialExperience({
    bool resetProject = false,
    bool startWithTour = true,
    bool resetProgress = false,
  }) async {
    await mindMapController.openOrResetTutorialProject(reset: resetProject);
    if (_disposed) return;

    var next = _persisted.copyWith(
      hasStartedFirstRun: true,
      checklistVisible: true,
    );
    if (resetProgress) {
      next = next.copyWith(
        tourCompleted: false,
        completedWalkthroughIds: const <String>{},
        completedChecklistIds: const <String>{},
        pausedWalkthroughIndex: null,
      );
    }
    _updatePersisted(next, notify: false);

    if (startWithTour) {
      startProductTour();
    } else {
      startWalkthrough();
    }
  }

  // ── Mode 1：Product Tour ──

  void startProductTour() {
    _standaloneCoachMark = null;
    _pendingDeferredPrompt = null;
    _walkthroughCelebrationVisible = false;
    _spotlightQueue = const <SpotlightLesson>[];
    _spotlightStepIndex = 0;
    _activeSpotlightDeferredKind = null;
    _tourStepIndex = 0;
    _activeMode = OnboardingMode.productTour;
    _updatePersisted(
      _persisted.copyWith(hasStartedFirstRun: true),
    );
  }

  void nextTourStep() {
    if (_activeMode != OnboardingMode.productTour) return;
    if (_tourStepIndex < tourSteps.length - 1) {
      _tourStepIndex++;
      _safeNotify();
      return;
    }
    _updatePersisted(
      _persisted.copyWith(
        hasStartedFirstRun: true,
        tourCompleted: true,
        checklistVisible: true,
        checklistExpanded: true,
      ),
      notify: false,
    );
    startWalkthrough();
  }

  void prevTourStep() {
    if (_activeMode != OnboardingMode.productTour || _tourStepIndex <= 0) {
      return;
    }
    _tourStepIndex--;
    _safeNotify();
  }

  void skipProductTour({bool enterWalkthrough = true}) {
    _updatePersisted(
      _persisted.copyWith(
        hasStartedFirstRun: true,
        tourCompleted: true,
        checklistVisible: true,
      ),
      notify: false,
    );
    if (enterWalkthrough) {
      startWalkthrough();
      return;
    }
    _activeMode = OnboardingMode.none;
    _standaloneCoachMark = null;
    _safeNotify();
  }

  // ── Mode 2：Interactive Walkthrough ──

  void startWalkthrough({int? startIndex}) {
    final int targetIndex;
    if (startIndex != null) {
      targetIndex = startIndex.clamp(0, walkthroughSteps.length - 1);
    } else {
      targetIndex = _resolveResumeWalkthroughIndex();
    }

    _activeMode = OnboardingMode.interactiveWalkthrough;
    _walkthroughStepIndex = targetIndex;
    _standaloneCoachMark = null;
    _walkthroughCoachMarkDismissed = false;
    _walkthroughCelebrationVisible = false;
    _pendingDeferredPrompt = null;
    _spotlightQueue = const <SpotlightLesson>[];
    _spotlightStepIndex = 0;
    _activeSpotlightDeferredKind = null;
    _stepBaseline = _captureBaseline();

    _updatePersisted(
      _persisted.copyWith(
        hasStartedFirstRun: true,
        checklistVisible: true,
        pausedWalkthroughIndex: isAllWalkthroughCompleted ? null : targetIndex,
      ),
      notify: false,
    );

    _focusWalkthroughTargetNode(walkthroughSteps[targetIndex].targetNodeId);
    _safeNotify();
  }

  void skipCurrentWalkthroughStep() {
    if (_activeMode != OnboardingMode.interactiveWalkthrough) return;

    // 优先寻找当前步骤之后的下一个未完成步骤
    int? nextIdx = _findIncompleteWalkthroughIndex(
      startAfter: _walkthroughStepIndex,
      wrapAround: false,
    );
    if (nextIdx == null && _walkthroughStepIndex < walkthroughSteps.length - 1) {
      nextIdx = _walkthroughStepIndex + 1;
    }

    if (nextIdx != null) {
      _walkthroughStepIndex = nextIdx;
      _walkthroughCoachMarkDismissed = false;
      _standaloneCoachMark = null;
      _stepBaseline = _captureBaseline();
      _updatePersisted(
        _persisted.copyWith(
          pausedWalkthroughIndex: isAllWalkthroughCompleted ? null : nextIdx,
        ),
        notify: false,
      );
      _focusWalkthroughTargetNode(walkthroughSteps[nextIdx].targetNodeId);
      _safeNotify();
      return;
    }

    // 已在最后一步点击跳过：保存首个剩余未完成步骤索引并平滑暂停，避免死循环。
    final firstIncomplete = _findIncompleteWalkthroughIndex(
      startAfter: -1,
      wrapAround: false,
    );
    _activeMode = OnboardingMode.none;
    _standaloneCoachMark = null;
    _stepBaseline = null;
    _updatePersisted(
      _persisted.copyWith(
        checklistVisible: true,
        pausedWalkthroughIndex: firstIncomplete,
      ),
    );
  }

  void pauseWalkthrough() {
    final int? savedIndex;
    if (isAllWalkthroughCompleted) {
      savedIndex = null;
    } else if (_activeMode == OnboardingMode.interactiveWalkthrough) {
      savedIndex = _walkthroughStepIndex;
    } else {
      savedIndex = _persisted.pausedWalkthroughIndex;
    }

    _activeMode = OnboardingMode.none;
    _standaloneCoachMark = null;
    _walkthroughCelebrationVisible = false;
    _stepBaseline = null;
    _updatePersisted(
      _persisted.copyWith(
        checklistVisible: true,
        pausedWalkthroughIndex: savedIndex,
      ),
    );
  }

  /// 选中并展开当前实战步骤对应的目标教学节点（供 UI「定位节点」按钮调用）。
  void focusCurrentTargetNode() {
    final nodeId = activeFocusNodeId;
    if (nodeId == null) return;
    _focusWalkthroughTargetNode(nodeId);
  }

  void dismissWalkthroughCelebration() {
    if (!_walkthroughCelebrationVisible) return;
    _walkthroughCelebrationVisible = false;
    _safeNotify();
  }

  // ── Mode 3：Coach Marks ──

  void showCoachMark(CoachMarkCue cue) {
    _pendingDeferredPrompt = null;
    _walkthroughCelebrationVisible = false;
    _standaloneCoachMark = cue;
    if (_activeMode != OnboardingMode.interactiveWalkthrough) {
      _spotlightQueue = const <SpotlightLesson>[];
      _spotlightStepIndex = 0;
      _activeSpotlightDeferredKind = null;
      _activeMode = OnboardingMode.coachMark;
    }
    _safeNotify();
  }

  void dismissCoachMark() {
    if (_standaloneCoachMark != null) {
      _standaloneCoachMark = null;
      if (_activeMode == OnboardingMode.coachMark) {
        _activeMode = OnboardingMode.none;
      }
      _safeNotify();
      return;
    }
    if (_activeMode == OnboardingMode.interactiveWalkthrough &&
        !_walkthroughCoachMarkDismissed) {
      _walkthroughCoachMarkDismissed = true;
      _safeNotify();
    }
  }

  // ── Mode 4：Feature Spotlight ──

  void showFeatureSpotlight(
    List<SpotlightLesson> lessons, {
    DeferredFeatureKind? deferredKind,
  }) {
    if (lessons.isEmpty) return;
    if (_activeMode == OnboardingMode.interactiveWalkthrough &&
        !isAllWalkthroughCompleted) {
      _updatePersisted(
        _persisted.copyWith(pausedWalkthroughIndex: _walkthroughStepIndex),
        notify: false,
      );
    }

    _spotlightQueue = List<SpotlightLesson>.unmodifiable(lessons);
    _spotlightStepIndex = 0;
    _activeSpotlightDeferredKind = deferredKind;
    _standaloneCoachMark = null;
    _pendingDeferredPrompt = null;
    _walkthroughCelebrationVisible = false;
    _activeMode = OnboardingMode.featureSpotlight;
    _safeNotify();
  }

  void nextSpotlightStep() {
    if (_activeMode != OnboardingMode.featureSpotlight) return;
    final current = currentSpotlightLesson;
    if (current?.completesChecklistItemId != null) {
      _markChecklistCompletedInternal(
        current!.completesChecklistItemId!,
        notify: false,
      );
    }

    if (_spotlightStepIndex < _spotlightQueue.length - 1) {
      _spotlightStepIndex++;
      _safeNotify();
      return;
    }

    final deferredKind = _activeSpotlightDeferredKind;
    if (deferredKind != null) {
      final lesson = OnboardingCatalog.deferredLessonFor(deferredKind);
      final prompted = Set<String>.from(_persisted.deferredPromptedKinds)
        ..add(deferredKind.name);
      final completed = Set<String>.from(_persisted.deferredCompletedKinds)
        ..add(deferredKind.name);
      _updatePersisted(
        _persisted.copyWith(
          deferredPromptedKinds: prompted,
          deferredCompletedKinds: completed,
        ),
        notify: false,
      );
      if (lesson.completesChecklistItemId != null) {
        _markChecklistCompletedInternal(
          lesson.completesChecklistItemId!,
          notify: false,
        );
      }
      _emitCompletionToast('已完成「${lesson.title}」小课堂');
    }

    _spotlightQueue = const <SpotlightLesson>[];
    _spotlightStepIndex = 0;
    _activeSpotlightDeferredKind = null;
    _activeMode = OnboardingMode.none;
    _safeNotify();
  }

  void dismissSpotlight() {
    if (_activeMode != OnboardingMode.featureSpotlight) return;
    _spotlightQueue = const <SpotlightLesson>[];
    _spotlightStepIndex = 0;
    _activeSpotlightDeferredKind = null;
    _activeMode = OnboardingMode.none;
    _safeNotify();
  }

  // ── Mode 5：Checklist ──

  void setChecklistVisible(bool visible) {
    if (_persisted.checklistVisible == visible) return;
    _updatePersisted(_persisted.copyWith(checklistVisible: visible));
  }

  void setChecklistExpanded(bool expanded) {
    if (_persisted.checklistExpanded == expanded) return;
    _updatePersisted(_persisted.copyWith(checklistExpanded: expanded));
  }

  void jumpToChecklistItem(String itemId) {
    final item = OnboardingCatalog.checklistItemById(itemId);
    if (item == null) return;

    if (item.walkthroughStepId != null) {
      final idx = OnboardingCatalog.walkthroughIndexById(
        item.walkthroughStepId!,
      );
      if (idx >= 0) {
        startWalkthrough(startIndex: idx);
      }
      return;
    }

    if (item.spotlightLessons.isNotEmpty) {
      showFeatureSpotlight(item.spotlightLessons);
    }
  }

  void markChecklistCompleted(String itemId) {
    _markChecklistCompletedInternal(itemId, notify: true);
  }

  void _markChecklistCompletedInternal(
    String itemId, {
    required bool notify,
  }) {
    final item = OnboardingCatalog.checklistItemById(itemId);
    final canonicalChecklistId = item?.id ?? itemId;
    final linkedWalkthroughId = item?.walkthroughStepId;

    final nextChecklist = Set<String>.from(_persisted.completedChecklistIds);
    final nextWalkthrough = Set<String>.from(
      _persisted.completedWalkthroughIds,
    );

    final checklistAdded = nextChecklist.add(canonicalChecklistId);
    final walkthroughAdded = linkedWalkthroughId != null &&
        nextWalkthrough.add(linkedWalkthroughId);
    if (!checklistAdded && !walkthroughAdded) return;

    final allWtDone = walkthroughSteps.every(
      (step) => nextWalkthrough.contains(step.id),
    );
    _updatePersisted(
      _persisted.copyWith(
        completedChecklistIds: nextChecklist,
        completedWalkthroughIds: nextWalkthrough,
        pausedWalkthroughIndex:
            allWtDone ? null : _persisted.pausedWalkthroughIndex,
      ),
      notify: notify,
    );
  }

  // ── 延迟按需教学（Deferred Feature Teaching）──

  /// 当用户首次触达某项高阶功能时调用。
  ///
  /// 仅在：未勾选「不再提示」、未询问过该功能、未完成过该功能教学、且当前无
  /// Product Tour / Walkthrough / Spotlight / 其他待确认弹窗阻塞时返回 `true`
  /// 并设置 [pendingDeferredPrompt]。
  bool maybePromptDeferredFeature(DeferredFeatureKind kind) {
    if (_persisted.neverAskDeferredFeatures) return false;
    if (_persisted.deferredPromptedKinds.contains(kind.name)) return false;
    if (_persisted.deferredCompletedKinds.contains(kind.name)) return false;
    if (_pendingDeferredPrompt != null) return false;
    if (_activeMode == OnboardingMode.productTour ||
        _activeMode == OnboardingMode.interactiveWalkthrough ||
        _activeMode == OnboardingMode.featureSpotlight) {
      return false;
    }

    _pendingDeferredPrompt = kind;
    _safeNotify();
    return true;
  }

  /// 用户在确认弹窗点击「开始教学」：记录已提示并立刻启动该功能的聚光灯小课堂。
  void acceptDeferredPrompt(DeferredFeatureKind kind) {
    _pendingDeferredPrompt = null;
    final prompted = Set<String>.from(_persisted.deferredPromptedKinds)
      ..add(kind.name);
    _updatePersisted(
      _persisted.copyWith(deferredPromptedKinds: prompted),
      notify: false,
    );

    final lesson = OnboardingCatalog.deferredLessonFor(kind);
    if (lesson.steps.isNotEmpty) {
      showFeatureSpotlight(lesson.steps, deferredKind: kind);
    } else if (lesson.coachMark != null) {
      showCoachMark(lesson.coachMark!);
    } else {
      _safeNotify();
    }
  }

  /// 用户点击「暂不需要」或勾选「不再提示」：记录已提示并立即持久化。
  void declineDeferredPrompt(
    DeferredFeatureKind kind, {
    bool neverAskAgain = false,
  }) {
    _pendingDeferredPrompt = null;
    final prompted = Set<String>.from(_persisted.deferredPromptedKinds)
      ..add(kind.name);
    _updatePersisted(
      _persisted.copyWith(
        deferredPromptedKinds: prompted,
        neverAskDeferredFeatures:
            neverAskAgain ? true : _persisted.neverAskDeferredFeatures,
      ),
    );
  }

  /// 允许用户主动重看任意延迟功能小课堂（不受已询问状态限制）。
  void replayDeferredLesson(DeferredFeatureKind kind) {
    final lesson = OnboardingCatalog.deferredLessonFor(kind);
    if (lesson.steps.isNotEmpty) {
      showFeatureSpotlight(lesson.steps, deferredKind: kind);
    } else if (lesson.coachMark != null) {
      showCoachMark(lesson.coachMark!);
    }
  }

  void clearCompletionToast() {
    if (_lastCompletionToast == null) return;
    _lastCompletionToast = null;
    _safeNotify();
  }

  /// 完整重置所有本地引导进度（供用户从帮助入口重新体验全套新手引导）。
  Future<void> resetAllProgress() async {
    _activeMode = OnboardingMode.none;
    _tourStepIndex = 0;
    _walkthroughStepIndex = 0;
    _stepBaseline = null;
    _standaloneCoachMark = null;
    _walkthroughCoachMarkDismissed = false;
    _spotlightQueue = const <SpotlightLesson>[];
    _spotlightStepIndex = 0;
    _activeSpotlightDeferredKind = null;
    _pendingDeferredPrompt = null;
    _walkthroughCelebrationVisible = false;
    _lastCompletionToast = null;

    _updatePersisted(OnboardingPersistedState());
    await flushPersistence();
  }

  // ── 自动实战完成检测 ──

  void _onMindMapChanged() {
    if (_disposed || _isEvaluatingWalkthrough) return;
    if (_activeMode != OnboardingMode.interactiveWalkthrough) return;
    if (!mindMapController.isActiveProjectTutorial) return;
    final project = mindMapController.activeProject;
    if (project == null) return;

    final step = currentWalkthroughStep;
    if (step == null) return;

    final baseline = _stepBaseline ?? _captureBaseline();
    _stepBaseline = baseline;

    _isEvaluatingWalkthrough = true;
    try {
      if (!_isStepSatisfied(step.id, project, baseline)) return;

      final nextWalkthrough = Set<String>.from(
        _persisted.completedWalkthroughIds,
      )..add(step.id);
      final nextChecklist = Set<String>.from(_persisted.completedChecklistIds)
        ..add(step.checklistItemId);

      final allDone = walkthroughSteps.every(
        (s) => nextWalkthrough.contains(s.id),
      );

      if (allDone) {
        _activeMode = OnboardingMode.none;
        _standaloneCoachMark = null;
        _stepBaseline = null;
        _walkthroughCelebrationVisible = true;
        _emitCompletionToast(
          '${step.completionSummary} 全部 5 步核心实战已完成！',
        );
        _updatePersisted(
          _persisted.copyWith(
            completedWalkthroughIds: nextWalkthrough,
            completedChecklistIds: nextChecklist,
            pausedWalkthroughIndex: null,
          ),
          notify: false,
        );
        mindMapController.markOnboardingCompleted();
        _safeNotify();
        return;
      }

      final nextIdx = _findIncompleteWalkthroughIndex(
        startAfter: _walkthroughStepIndex,
        wrapAround: true,
        completedOverride: nextWalkthrough,
      );

      _emitCompletionToast(step.completionSummary);
      if (nextIdx != null) {
        _walkthroughStepIndex = nextIdx;
        _walkthroughCoachMarkDismissed = false;
        _standaloneCoachMark = null;
        _stepBaseline = _captureBaseline();
      }

      _updatePersisted(
        _persisted.copyWith(
          completedWalkthroughIds: nextWalkthrough,
          completedChecklistIds: nextChecklist,
          pausedWalkthroughIndex: nextIdx,
        ),
      );
    } finally {
      _isEvaluatingWalkthrough = false;
    }
  }

  bool _isStepSatisfied(
    String stepId,
    MindMapProject project,
    _WalkthroughStepBaseline baseline,
  ) {
    switch (stepId) {
      case WalkthroughStepIds.addChild:
        final addNode = project.nodes[TutorialProjectFactory.nodeAddId];
        return addNode != null &&
            addNode.childrenIds.length > baseline.addNodeChildCount;

      case WalkthroughStepIds.editTitle:
        if (mindMapController.editingNodeId ==
            TutorialProjectFactory.nodeEditId) {
          return false;
        }
        final editNode = project.nodes[TutorialProjectFactory.nodeEditId];
        if (editNode == null) return false;
        final trimmed = editNode.title.trim();
        return trimmed.isNotEmpty &&
            trimmed != baseline.editNodeInitialTitle.trim();

      case WalkthroughStepIds.taskOrFold:
        final taskNode = project.nodes[TutorialProjectFactory.nodeTaskId];
        final foldNode = project.nodes[TutorialProjectFactory.nodeFoldId];
        return (taskNode != null && taskNode.isDone) ||
            (foldNode != null && foldNode.isCollapsed);

      case WalkthroughStepIds.styleNode:
        final styleNode = project.nodes[TutorialProjectFactory.nodeStyleId];
        if (styleNode == null) return false;
        if (styleNode.style != baseline.styleNodeInitialStyle) {
          return true;
        }
        if (isMarkdownFormatActive(styleNode.title, MdInlineFormat.bold) ||
            isMarkdownFormatActive(
              styleNode.title,
              MdInlineFormat.strikethrough,
            ) ||
            isMarkdownFormatActive(styleNode.title, MdInlineFormat.italic) ||
            isMarkdownFormatActive(styleNode.title, MdInlineFormat.underline)) {
          return true;
        }
        return styleNode.title != baseline.styleNodeInitialTitle &&
            (styleNode.title.contains('**') || styleNode.title.contains('~~'));

      case WalkthroughStepIds.connectOrRelate:
        final orphan = project.nodes[TutorialProjectFactory.freeOrphanId];
        final orphanConnected =
            orphan != null && orphan.parentId != null && !orphan.isFloating;
        final addedRelationship =
            project.relationships.length > baseline.relationshipCount;
        return orphanConnected || addedRelationship;

      default:
        return false;
    }
  }

  _WalkthroughStepBaseline _captureBaseline() {
    final project = mindMapController.isActiveProjectTutorial
        ? mindMapController.activeProject
        : null;
    final addNode = project?.nodes[TutorialProjectFactory.nodeAddId];
    final editNode = project?.nodes[TutorialProjectFactory.nodeEditId];
    final styleNode = project?.nodes[TutorialProjectFactory.nodeStyleId];

    return _WalkthroughStepBaseline(
      addNodeChildCount: addNode?.childrenIds.length ?? 0,
      editNodeInitialTitle:
          editNode?.title ?? TutorialProjectFactory.initialEditNodeTitle,
      styleNodeInitialStyle: styleNode?.style ?? const NodeStyle(),
      styleNodeInitialTitle: styleNode?.title ?? '',
      relationshipCount: project?.relationships.length ?? 0,
    );
  }

  int _resolveResumeWalkthroughIndex() {
    final paused = _persisted.pausedWalkthroughIndex;
    if (paused != null && paused >= 0 && paused < walkthroughSteps.length) {
      if (!isWalkthroughStepCompleted(walkthroughSteps[paused].id)) {
        return paused;
      }
    }
    return _findIncompleteWalkthroughIndex(startAfter: -1, wrapAround: false) ??
        0;
  }

  int? _findIncompleteWalkthroughIndex({
    required int startAfter,
    required bool wrapAround,
    Set<String>? completedOverride,
  }) {
    final completed = completedOverride ?? _persisted.completedWalkthroughIds;
    for (var i = startAfter + 1; i < walkthroughSteps.length; i++) {
      if (!completed.contains(walkthroughSteps[i].id)) {
        return i;
      }
    }
    if (wrapAround) {
      for (var i = 0; i <= startAfter && i < walkthroughSteps.length; i++) {
        if (!completed.contains(walkthroughSteps[i].id)) {
          return i;
        }
      }
    }
    return null;
  }

  void _focusWalkthroughTargetNode(String nodeId) {
    if (!mindMapController.isActiveProjectTutorial) return;
    final project = mindMapController.activeProject;
    if (project == null || !project.nodes.containsKey(nodeId)) return;
    if (mindMapController.isEditing) return;

    _isEvaluatingWalkthrough = true;
    try {
      mindMapController.expandAncestorsOf(nodeId);
      mindMapController.selectNode(nodeId);
    } finally {
      _isEvaluatingWalkthrough = false;
    }
  }

  void _emitCompletionToast(String message) {
    _lastCompletionToast = message;
    _completionToastRevision++;
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    mindMapController.removeListener(_onMindMapChanged);
    super.dispose();
  }
}
