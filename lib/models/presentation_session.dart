/// Ephemeral laser / fading ink mode during canvas presentation walkthrough.
enum PresentationLaserMode {
  off,
  laser,
}

/// Per-project/sheet custom slide order and skipped step configuration.
class PresentationDeckConfig {
  const PresentationDeckConfig({
    this.customOrder = const <String>[],
    this.skippedNodeIds = const <String>{},
  });

  final List<String> customOrder;
  final Set<String> skippedNodeIds;

  bool get hasCustomizations =>
      customOrder.isNotEmpty || skippedNodeIds.isNotEmpty;

  PresentationDeckConfig copyWith({
    List<String>? customOrder,
    Set<String>? skippedNodeIds,
  }) {
    return PresentationDeckConfig(
      customOrder: customOrder ?? this.customOrder,
      skippedNodeIds: skippedNodeIds ?? this.skippedNodeIds,
    );
  }
}

/// Active presentation walkthrough session state held by [MindMapController].
class PresentationSessionState {
  const PresentationSessionState({
    this.isActive = false,
    this.allSteps = const <String>[],
    this.visibleSteps = const <String>[],
    this.skippedNodeIds = const <String>{},
    this.currentIndex = 0,
    this.showSpeakerNotes = false,
    this.showSequenceDrawer = false,
    this.laserMode = PresentationLaserMode.off,
    this.savedCollapsedNodeIds = const <String>{},
    this.savedFocusBranchMode = false,
    this.savedDrillDownRootId,
    this.savedSelectedNodeId,
  });

  static const PresentationSessionState inactive = PresentationSessionState();

  final bool isActive;

  /// Ordered node IDs including skipped nodes (used by the sequence drawer).
  final List<String> allSteps;

  /// Ordered node IDs excluding skipped nodes (walked through during presentation).
  final List<String> visibleSteps;

  /// Node IDs currently skipped in the presentation walkthrough.
  final Set<String> skippedNodeIds;

  /// Zero-based index into [visibleSteps].
  final int currentIndex;

  final bool showSpeakerNotes;
  final bool showSequenceDrawer;
  final PresentationLaserMode laserMode;

  /// Snapshot captured on presentation start for clean restoration on exit.
  final Set<String> savedCollapsedNodeIds;
  final bool savedFocusBranchMode;
  final String? savedDrillDownRootId;
  final String? savedSelectedNodeId;

  int get totalSteps => visibleSteps.length;

  String? get activeNodeId {
    if (!isActive || visibleSteps.isEmpty) return null;
    if (currentIndex < 0 || currentIndex >= visibleSteps.length) return null;
    return visibleSteps[currentIndex];
  }

  bool get canGoPrevious => isActive && currentIndex > 0;
  bool get canGoNext =>
      isActive && visibleSteps.isNotEmpty && currentIndex < visibleSteps.length - 1;
  bool get isLaserActive =>
      isActive && laserMode == PresentationLaserMode.laser;

  PresentationSessionState copyWith({
    bool? isActive,
    List<String>? allSteps,
    List<String>? visibleSteps,
    Set<String>? skippedNodeIds,
    int? currentIndex,
    bool? showSpeakerNotes,
    bool? showSequenceDrawer,
    PresentationLaserMode? laserMode,
    Set<String>? savedCollapsedNodeIds,
    bool? savedFocusBranchMode,
    String? savedDrillDownRootId,
    bool clearSavedDrillDownRootId = false,
    String? savedSelectedNodeId,
    bool clearSavedSelectedNodeId = false,
  }) {
    return PresentationSessionState(
      isActive: isActive ?? this.isActive,
      allSteps: allSteps ?? this.allSteps,
      visibleSteps: visibleSteps ?? this.visibleSteps,
      skippedNodeIds: skippedNodeIds ?? this.skippedNodeIds,
      currentIndex: currentIndex ?? this.currentIndex,
      showSpeakerNotes: showSpeakerNotes ?? this.showSpeakerNotes,
      showSequenceDrawer: showSequenceDrawer ?? this.showSequenceDrawer,
      laserMode: laserMode ?? this.laserMode,
      savedCollapsedNodeIds:
          savedCollapsedNodeIds ?? this.savedCollapsedNodeIds,
      savedFocusBranchMode: savedFocusBranchMode ?? this.savedFocusBranchMode,
      savedDrillDownRootId: clearSavedDrillDownRootId
          ? null
          : (savedDrillDownRootId ?? this.savedDrillDownRootId),
      savedSelectedNodeId: clearSavedSelectedNodeId
          ? null
          : (savedSelectedNodeId ?? this.savedSelectedNodeId),
    );
  }
}
