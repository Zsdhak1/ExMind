part of 'mind_map_controller.dart';

/// Native canvas presentation walkthrough session controls on [MindMapController].
extension MindMapControllerPresentation on MindMapController {
  PresentationSessionState get presentationSession => _presentationSession;
  bool get isPresenting => _presentationSession.isActive;
  String? get presentationActiveNodeId => _presentationSession.activeNodeId;

  MindNode? get presentationActiveNode {
    final id = presentationActiveNodeId;
    final project = _activeProject;
    if (id == null || project == null) return null;
    return project.nodes[id];
  }

  String? _presentationConfigKeyFor(MindMapProject? project) {
    if (project == null) return null;
    return '${project.id}:${project.activeSheetId}';
  }

  PresentationDeckConfig get activePresentationDeckConfig {
    final key = _presentationConfigKeyFor(_activeProject);
    if (key == null) return const PresentationDeckConfig();
    return _presentationDeckConfigs[key] ?? const PresentationDeckConfig();
  }

  /// Builds the default depth-first pre-order traversal starting at the root node,
  /// followed by any floating topic subtrees.
  List<String> buildDefaultPresentationOrder(MindMapProject project) {
    final result = <String>[];
    final visited = <String>{};

    void dfs(String nodeId) {
      if (!visited.add(nodeId)) return;
      final node = project.nodes[nodeId];
      if (node == null) return;
      result.add(nodeId);
      for (final childId in node.childrenIds) {
        dfs(childId);
      }
    }

    if (project.nodes.containsKey(project.rootNodeId)) {
      dfs(project.rootNodeId);
    }

    // Append any floating roots / disconnected subtrees deterministically.
    for (final node in project.nodes.values) {
      if (!visited.contains(node.id) &&
          (node.parentId == null || !project.nodes.containsKey(node.parentId!))) {
        dfs(node.id);
      }
    }
    for (final id in project.nodes.keys) {
      if (!visited.contains(id)) {
        dfs(id);
      }
    }
    return result;
  }

  /// Resolves the ordered step list and visible (non-skipped) steps for [project].
  ({List<String> allSteps, List<String> visibleSteps, Set<String> skippedIds})
      _resolvePresentationSteps(
    MindMapProject project,
    PresentationDeckConfig config,
  ) {
    final defaultOrder = buildDefaultPresentationOrder(project);
    final validIds = defaultOrder.toSet();

    final allSteps = <String>[];
    final seen = <String>{};
    for (final id in config.customOrder) {
      if (validIds.contains(id) && seen.add(id)) {
        allSteps.add(id);
      }
    }
    for (final id in defaultOrder) {
      if (seen.add(id)) {
        allSteps.add(id);
      }
    }

    final skippedIds = config.skippedNodeIds.where(validIds.contains).toSet();
    var visibleSteps =
        allSteps.where((id) => !skippedIds.contains(id)).toList();
    if (visibleSteps.isEmpty && allSteps.isNotEmpty) {
      skippedIds.remove(allSteps.first);
      visibleSteps = <String>[allSteps.first];
    }
    return (
      allSteps: List<String>.unmodifiable(allSteps),
      visibleSteps: List<String>.unmodifiable(visibleSteps),
      skippedIds: Set<String>.unmodifiable(skippedIds),
    );
  }

  /// Temporarily expands [nodeId] and all of its collapsed ancestors in-memory
  /// without mutating undo stacks, dirty flags, timestamps, or saving to disk.
  void _revealNodeForPresentationInMemory(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final target = project.nodes[nodeId];
    if (target == null) return;

    Map<String, MindNode>? updatedNodes;
    if (target.isCollapsed && target.hasChildren) {
      updatedNodes ??= Map<String, MindNode>.from(project.nodes);
      updatedNodes[target.id] = target.copyWith(isCollapsed: false);
    }

    MindNode? current = target;
    final visited = <String>{target.id};
    while (current != null && current.parentId != null) {
      final parentId = current.parentId!;
      if (!visited.add(parentId)) break;
      final parent = project.nodes[parentId];
      if (parent == null) break;
      if (parent.isCollapsed) {
        updatedNodes ??= Map<String, MindNode>.from(project.nodes);
        updatedNodes[parent.id] = parent.copyWith(isCollapsed: false);
      }
      current = parent;
    }

    if (updatedNodes != null) {
      _activeProject = project.copyWith(nodes: updatedNodes);
    }
  }

  /// Restores the exact collapse states captured before entering presentation
  /// mode without mutating undo stacks, dirty flags, or triggering saves.
  void _restorePresentationCollapsedStatesInMemory(
    Set<String> savedCollapsedIds,
  ) {
    final project = _activeProject;
    if (project == null) return;
    Map<String, MindNode>? updatedNodes;
    for (final entry in project.nodes.entries) {
      final shouldBeCollapsed = savedCollapsedIds.contains(entry.key);
      if (entry.value.isCollapsed != shouldBeCollapsed) {
        updatedNodes ??= Map<String, MindNode>.from(project.nodes);
        updatedNodes[entry.key] = entry.value.copyWith(
          isCollapsed: shouldBeCollapsed,
        );
      }
    }
    if (updatedNodes != null) {
      _activeProject = project.copyWith(nodes: updatedNodes);
    }
  }

  /// Enters native canvas presentation walkthrough mode.
  bool startPresentation({String? startNodeId}) {
    final project = _activeProject;
    if (project == null || project.nodes.isEmpty) return false;
    if (_presentationSession.isActive) return true;

    editingNodeId = null;
    editingReplaceInitialText = null;

    final savedCollapsedIds = <String>{
      for (final entry in project.nodes.entries)
        if (entry.value.isCollapsed) entry.key,
    };
    final savedFocusBranchMode = isFocusBranchMode;
    final savedDrillDownRootId = _drillDownRootId;
    final savedSelectedNodeId = selectedNodeId;

    final config = activePresentationDeckConfig;
    final resolved = _resolvePresentationSteps(project, config);
    if (resolved.visibleSteps.isEmpty) return false;

    var initialIndex = 0;
    if (startNodeId != null) {
      final idx = resolved.visibleSteps.indexOf(startNodeId);
      if (idx >= 0) initialIndex = idx;
    }

    // Clear drill-down during presentation so spatial context stays visible.
    _drillDownRootId = null;

    final activeId = resolved.visibleSteps[initialIndex];
    _revealNodeForPresentationInMemory(activeId);
    _setSingleSelectionInternal(activeId);

    _presentationSession = PresentationSessionState(
      isActive: true,
      allSteps: resolved.allSteps,
      visibleSteps: resolved.visibleSteps,
      skippedNodeIds: resolved.skippedIds,
      currentIndex: initialIndex,
      showSpeakerNotes: false,
      showSequenceDrawer: false,
      laserMode: PresentationLaserMode.off,
      savedCollapsedNodeIds: Set<String>.unmodifiable(savedCollapsedIds),
      savedFocusBranchMode: savedFocusBranchMode,
      savedDrillDownRootId: savedDrillDownRootId,
      savedSelectedNodeId: savedSelectedNodeId,
    );

    _safeNotify();
    return true;
  }

  /// Exits presentation mode and restores original collapse, focus, drill-down,
  /// and selection state without mutating history or saving.
  bool exitPresentation({bool notify = true}) {
    if (!_presentationSession.isActive) return false;
    final session = _presentationSession;
    _presentationSession = PresentationSessionState.inactive;

    _restorePresentationCollapsedStatesInMemory(session.savedCollapsedNodeIds);
    isFocusBranchMode = session.savedFocusBranchMode;
    _drillDownRootId = session.savedDrillDownRootId;

    final project = _activeProject;
    final prevSelected = session.savedSelectedNodeId;
    if (project != null &&
        prevSelected != null &&
        project.nodes.containsKey(prevSelected)) {
      _setSingleSelectionInternal(prevSelected);
    } else if (project != null) {
      _setSingleSelectionInternal(project.rootNodeId);
    } else {
      selectedNodeId = null;
      _selectionAnchorId = null;
      _selectedNodeIds.clear();
    }

    if (notify) {
      _safeNotify();
    }
    return true;
  }

  bool jumpToPresentationStep(int index) {
    if (!_presentationSession.isActive) return false;
    final visible = _presentationSession.visibleSteps;
    if (visible.isEmpty) return false;
    final clamped = index.clamp(0, visible.length - 1);
    if (clamped == _presentationSession.currentIndex &&
        selectedNodeId == visible[clamped]) {
      return false;
    }
    final targetId = visible[clamped];
    _revealNodeForPresentationInMemory(targetId);
    _setSingleSelectionInternal(targetId);
    _presentationSession = _presentationSession.copyWith(currentIndex: clamped);
    _safeNotify();
    return true;
  }

  bool nextPresentationStep() {
    if (!_presentationSession.canGoNext) return false;
    return jumpToPresentationStep(_presentationSession.currentIndex + 1);
  }

  bool previousPresentationStep() {
    if (!_presentationSession.canGoPrevious) return false;
    return jumpToPresentationStep(_presentationSession.currentIndex - 1);
  }

  bool jumpToFirstPresentationStep() {
    if (!_presentationSession.isActive ||
        _presentationSession.visibleSteps.isEmpty) {
      return false;
    }
    return jumpToPresentationStep(0);
  }

  bool jumpToLastPresentationStep() {
    if (!_presentationSession.isActive ||
        _presentationSession.visibleSteps.isEmpty) {
      return false;
    }
    return jumpToPresentationStep(_presentationSession.visibleSteps.length - 1);
  }

  bool jumpToPresentationNode(String nodeId) {
    if (!_presentationSession.isActive) return false;
    final idx = _presentationSession.visibleSteps.indexOf(nodeId);
    if (idx < 0) return false;
    return jumpToPresentationStep(idx);
  }

  void togglePresentationSpeakerNotes({bool? forceValue}) {
    if (!_presentationSession.isActive) return;
    final next = forceValue ?? !_presentationSession.showSpeakerNotes;
    if (next == _presentationSession.showSpeakerNotes) return;
    _presentationSession = _presentationSession.copyWith(
      showSpeakerNotes: next,
    );
    _safeNotify();
  }

  void togglePresentationSequenceDrawer({bool? forceValue}) {
    if (!_presentationSession.isActive) return;
    final next = forceValue ?? !_presentationSession.showSequenceDrawer;
    if (next == _presentationSession.showSequenceDrawer) return;
    _presentationSession = _presentationSession.copyWith(
      showSequenceDrawer: next,
    );
    _safeNotify();
  }

  void togglePresentationLaser({bool? forceValue}) {
    if (!_presentationSession.isActive) return;
    final nextEnabled = forceValue ?? !_presentationSession.isLaserActive;
    final nextMode =
        nextEnabled ? PresentationLaserMode.laser : PresentationLaserMode.off;
    if (nextMode == _presentationSession.laserMode) return;
    _presentationSession = _presentationSession.copyWith(laserMode: nextMode);
    _safeNotify();
  }

  void _applyPresentationDeckConfig(PresentationDeckConfig nextConfig) {
    final project = _activeProject;
    final key = _presentationConfigKeyFor(project);
    if (project == null || key == null) return;

    if (nextConfig.hasCustomizations) {
      _presentationDeckConfigs[key] = nextConfig;
    } else {
      _presentationDeckConfigs.remove(key);
    }

    if (_presentationSession.isActive) {
      final prevActiveId = _presentationSession.activeNodeId;
      final resolved = _resolvePresentationSteps(project, nextConfig);
      var nextIndex = _presentationSession.currentIndex;
      if (prevActiveId != null) {
        final foundIdx = resolved.visibleSteps.indexOf(prevActiveId);
        if (foundIdx >= 0) {
          nextIndex = foundIdx;
        } else {
          nextIndex = nextIndex.clamp(
            0,
            math.max(0, resolved.visibleSteps.length - 1),
          );
        }
      } else {
        nextIndex = 0;
      }
      final nextActiveId = resolved.visibleSteps.isEmpty
          ? null
          : resolved.visibleSteps[nextIndex];
      if (nextActiveId != null) {
        _revealNodeForPresentationInMemory(nextActiveId);
        _setSingleSelectionInternal(nextActiveId);
      }
      _presentationSession = _presentationSession.copyWith(
        allSteps: resolved.allSteps,
        visibleSteps: resolved.visibleSteps,
        skippedNodeIds: resolved.skippedIds,
        currentIndex: nextIndex,
      );
    }
    _safeNotify();
  }

  /// Reorders a step in the per-project presentation sequence.
  void reorderPresentationStep(int oldIndex, int newIndex) {
    final project = _activeProject;
    if (project == null) return;
    final currentConfig = activePresentationDeckConfig;
    final resolved = _resolvePresentationSteps(project, currentConfig);
    final list = List<String>.from(resolved.allSteps);
    if (oldIndex < 0 ||
        oldIndex >= list.length ||
        newIndex < 0 ||
        newIndex >= list.length ||
        oldIndex == newIndex) {
      return;
    }
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    _applyPresentationDeckConfig(
      currentConfig.copyWith(customOrder: List<String>.unmodifiable(list)),
    );
  }

  /// Toggles whether [nodeId] is skipped during presentation walkthrough.
  /// Always preserves at least one visible step.
  bool togglePresentationStepSkipped(String nodeId) {
    final project = _activeProject;
    if (project == null || !project.nodes.containsKey(nodeId)) return false;
    final currentConfig = activePresentationDeckConfig;
    final resolved = _resolvePresentationSteps(project, currentConfig);
    final nextSkipped = Set<String>.from(resolved.skippedIds);
    if (nextSkipped.contains(nodeId)) {
      nextSkipped.remove(nodeId);
    } else {
      if (resolved.visibleSteps.length <= 1 &&
          resolved.visibleSteps.contains(nodeId)) {
        return false;
      }
      nextSkipped.add(nodeId);
    }
    _applyPresentationDeckConfig(
      currentConfig.copyWith(
        skippedNodeIds: Set<String>.unmodifiable(nextSkipped),
      ),
    );
    return true;
  }

  /// Resets the per-project custom presentation order and skipped steps to default DFS.
  void resetPresentationOrder() {
    _applyPresentationDeckConfig(const PresentationDeckConfig());
  }
}
