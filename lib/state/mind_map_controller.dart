import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../canvas/markdown_node_content.dart';
import '../canvas/tree_layout_engine.dart';
import '../models/ai_config.dart';
import '../models/github_sync_config.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/node_chat.dart';
import '../models/node_template.dart';
import '../models/project_index.dart';
import '../models/project_snapshot.dart';
import '../models/selective_diff_merge.dart';
import '../services/project_snapshot_service.dart';
import '../models/share_link_record.dart';
import '../models/sync_audit_entry.dart';
import '../models/sync_conflict_diff.dart';
import '../models/tutorial_project_factory.dart';
import '../services/ai_document_reader_service.dart';
import '../services/ai_service.dart';
import '../services/attachment_service.dart';
import '../services/credential_store.dart';
import '../services/github_sync_service.dart';
import '../services/global_search_service.dart';
import '../services/harness_bridge_service.dart';
import '../services/media_preview_service.dart';
import '../services/online_file_service.dart';
import '../services/share_relay_service.dart';
import '../services/thumbnail_service.dart';
import '../storage/storage_repository.dart';
import '../theme/node_palette.dart';
import '../theme/surface_tuning.dart';

part 'mind_map_controller_appearance.dart';
part 'mind_map_controller_ai.dart';
part 'mind_map_controller_harness.dart';
part 'mind_map_controller_harness_edits.dart';
part 'mind_map_controller_nodes.dart';
part 'mind_map_controller_sync.dart';

/// 应用启动时默认进入的视图。
enum StartupViewMode {
  lastProject,
  projectHome,
}

/// 项目网格排序方式。
enum ProjectSortOrder {
  updatedDesc,
  nameAsc,
  nodeCountDesc,
}

/// 画布鼠标滚轮的默认交互模式。
enum CanvasWheelMode {
  zoom,
  pan,
}

/// 双击空白画布时的默认动作。
enum CanvasBlankDoubleClickAction {
  createFloatingNode,
  fitToScreen,
  none,
}

/// 自动排版模式下，拖放目标卡片的落点区域。
enum DropZone {
  above,
  inside,
  below,
}

/// 画布内查找过滤条件（支持与关键字组合筛选）。
enum CanvasNodeFilter {
  all,
  undoneTasks,
  deliverables,
  media,
  floating,
}

/// 多选节点对齐与等距分布方式。
enum NodeAlignment {
  left,
  centerX,
  right,
  top,
  centerY,
  bottom,
  distributeHorizontal,
  distributeVertical,
}

/// 待用户审阅的 AI 新增节点批次（支持画布上全部接受 / 仅保留选中 / 全部拒绝）。
class AiPendingReviewSession {
  AiPendingReviewSession({
    required this.projectId,
    required this.sheetId,
    required this.parentNodeId,
    required this.summary,
    required Set<String> pendingNodeIds,
    required Set<String> keptNodeIds,
    required this.preSnapshot,
  })  : pendingNodeIds = Set<String>.unmodifiable(pendingNodeIds),
        keptNodeIds = Set<String>.unmodifiable(keptNodeIds);

  final String projectId;
  final String sheetId;
  final String parentNodeId;
  final String summary;
  final Set<String> pendingNodeIds;
  final Set<String> keptNodeIds;
  final MindMapProject preSnapshot;

  int get totalCount => pendingNodeIds.length;
  int get keptCount => keptNodeIds.length;

  AiPendingReviewSession copyWith({
    String? summary,
    Set<String>? keptNodeIds,
  }) {
    return AiPendingReviewSession(
      projectId: projectId,
      sheetId: sheetId,
      parentNodeId: parentNodeId,
      summary: summary ?? this.summary,
      pendingNodeIds: pendingNodeIds,
      keptNodeIds: keptNodeIds ?? this.keptNodeIds,
      preSnapshot: preSnapshot,
    );
  }
}

/// AI 画布协作动效事件类型（驱动独立 GPU 动效层，不污染撤销栈与主模型）。
enum AiCanvasEffectKind {
  nodesInserted,
  nodesUpdated,
  nodesAccepted,
  nodesRejected,
}

/// 单次 AI / MCP 画布操作动效事件。
class AiCanvasEffectEvent {
  const AiCanvasEffectEvent({
    required this.id,
    required this.kind,
    required this.projectId,
    required this.sheetId,
    required this.nodeIds,
    this.parentNodeId,
    this.sourceLabel = 'AI 助手',
    this.actionSummary,
    this.isFromMcp = false,
    this.isCompletion = false,
  });

  final int id;
  final AiCanvasEffectKind kind;
  final String projectId;
  final String sheetId;
  final String? parentNodeId;
  final List<String> nodeIds;
  final String sourceLabel;
  final String? actionSummary;
  final bool isFromMcp;
  final bool isCompletion;
}

/// 流式生成中的节点对话草稿快照（展示推理过程与实时正文）。
class AiStreamingDraft {
  const AiStreamingDraft({
    this.content = '',
    this.reasoning = '',
    this.modelName = '',
    this.contextLabels = const <String>[],
  });

  final String content;
  final String reasoning;
  final String modelName;
  final List<String> contextLabels;

  AiStreamingDraft copyWith({
    String? content,
    String? reasoning,
    String? modelName,
    List<String>? contextLabels,
  }) {
    return AiStreamingDraft(
      content: content ?? this.content,
      reasoning: reasoning ?? this.reasoning,
      modelName: modelName ?? this.modelName,
      contextLabels: contextLabels ?? this.contextLabels,
    );
  }
}

/// 导图大管家（核心壳）：管理项目生命周期、选区、撤销重做与串行防抖存盘；
/// 外观偏好、内置 AI 协作、本地 MCP/Hook 与节点/剪贴板编辑分别拆分在对应 part 模块中。
class MindMapController extends ChangeNotifier {
  MindMapController({
    required this._storage,
    ProjectSnapshotRepository? snapshotRepository,
    CredentialStore? credentialStore,
    AiService? aiService,
    AiConfig? initialAiConfig,
    HarnessBridgeService? harnessBridge,
    GitHubSyncService? githubSyncService,
    this.persistAppearance = true,
    this.enableLocalBridge = false,
  })  : _snapshots = snapshotRepository ?? (persistAppearance
            ? createPlatformSnapshotRepository()
            : InMemoryProjectSnapshotRepository()),
        _credentialStore = credentialStore ??
            (persistAppearance
                ? createPlatformCredentialStore()
                : InMemoryCredentialStore()),
        _aiService = aiService ?? HttpAiService(),
        _aiConfig = initialAiConfig ?? const AiConfig(),
        _harnessBridge = harnessBridge ?? createHarnessBridgeService(),
        _githubSyncService = githubSyncService ?? GitHubSyncService(),
        _onboardingCompleted = !persistAppearance;

  static const int _maxHistoryLength = 100;
  static const Duration _saveDebounceDuration = Duration(milliseconds: 500);
  static const Uuid _uuid = Uuid();
  static const String _prefThemeMode = 'exmind.appearance.themeMode';
  static const String _prefSurfaceLighting = 'exmind.appearance.surfaceLighting';
  static const String _prefSurfaceFinish = 'exmind.appearance.surfaceFinish';
  static const String _prefTactileMotion = 'exmind.appearance.tactileMotion';
  static const String _prefAiCanvasEffects = 'exmind.appearance.aiCanvasEffects';
  static const String _prefSingleCharTypeToEdit =
      'exmind.appearance.singleCharTypeToEdit';
  static const String _prefCanvasWheelMode = 'exmind.appearance.canvasWheelMode';
  static const String _prefCanvasBlankDoubleClickAction =
      'exmind.appearance.canvasBlankDoubleClickAction';
  static const String _prefDensity = 'exmind.appearance.density';
  static const String _prefAccentSeed = 'exmind.appearance.accentSeed';
  static const String _prefUiScale = 'exmind.appearance.uiScale';
  static const String _prefAiBaseUrl = 'exmind.ai.baseUrl';
  static const String _prefAiApiKey = 'exmind.ai.apiKey';
  static const String _prefAiModel = 'exmind.ai.model';
  static const String _prefAiTemperature = 'exmind.ai.temperature';
  static const String _prefAiConfigV2 = 'exmind.ai.config_v2';
  static const String _prefAiContextScope = 'exmind.ai.contextScope';
  static const String _prefAiFetchWebLinks = 'exmind.ai.fetchWebLinks';
  static const String _prefMcpEnabled = 'exmind.mcp.enabled';
  static const String _prefMcpPort = 'exmind.mcp.port';
  static const String _prefTrayKeepAlive = 'exmind.tray.keepAlive';
  static const String _prefCustomTemplates = 'exmind.templates.custom';
  static const String _prefGitHubSyncConfig = 'exmind.github.syncConfig';
  static const String _prefOnboardingCompleted = 'exmind.onboarding.completed';
  static const String _prefInspectorNotePreview = 'exmind.inspector.notePreview';
  static const String _prefStartupView = 'exmind.workspace.startupView';
  static const String _prefProjectHomeSortOrder =
      'exmind.workspace.projectHomeSortOrder';
  static const String _prefWorkspaceMinimapVisible =
      'exmind.workspace.minimapVisible';
  static const String _prefWorkspaceLeftSidebarVisible =
      'exmind.workspace.leftSidebarVisible';
  static const String _prefWorkspaceInspectorVisible =
      'exmind.workspace.inspectorVisible';
  static const String _prefShareLinkHistory = 'exmind.share.linkHistory.v1';
  static const int _maxShareLinkHistoryCount = 100;
  static const String _prefGitHubSyncAudit = 'exmind.github.syncAudit.v1';
  static const int _maxSyncAuditEntries = 100;
  static const String _prefWebEphemeralCredentials =
      'exmind.security.webEphemeralCredentials';
  static const String _secretAiApiKeys = 'exmind.secret.ai.apiKeys';
  static const String _secretGitHubToken = 'exmind.secret.github.token';
  static const String _secretShareDeleteTokens =
      'exmind.secret.share.deleteTokens';
  static const Color _defaultAccentSeed = Color(0xFF3B6EF5);
  static const double _freeDragActivationThreshold = 3.0;

  /// 按项目与节点联合生成唯一聊天存储键，彻底避免不同项目的 `'root'` 节点互相覆盖聊天记录。
  static String chatStorageKey(String projectId, String nodeId) =>
      '${projectId}__$nodeId';

  final ProjectStorageRepository _storage;
  final ProjectSnapshotRepository _snapshots;
  final CredentialStore _credentialStore;
  final _lastAutomaticSnapshot = <String, DateTime>{};

  ProjectStorageRepository get storage => _storage;
  ProjectIndex get projectIndex => _index;

  Future<List<ProjectSnapshotMeta>> listProjectSnapshots(String projectId) =>
      _snapshots.listSnapshots(projectId);

  Future<ProjectSnapshotRecord?> loadProjectSnapshotRecord(
    String projectId,
    String snapshotId,
  ) => _snapshots.loadSnapshot(projectId, snapshotId);

  Future<void> deleteProjectSnapshot(String projectId, String snapshotId) =>
      _snapshots.deleteSnapshot(projectId, snapshotId);

  Future<ProjectSnapshotMeta?> createProjectSnapshot({
    String? projectId,
    String reason = '手动快照',
    bool skipIfSameHash = false,
  }) async {
    final id = projectId ?? _activeProject?.id;
    if (id == null || isViewingSharedProject) return null;
    final project = await loadProjectSnapshot(id);
    if (project == null) return null;
    return recordProjectSnapshot(
      project,
      reason: reason,
      skipIfSameHash: skipIfSameHash,
    );
  }

  Future<ProjectSnapshotMeta?> recordProjectSnapshot(
    MindMapProject project, {
    required String reason,
    bool skipIfSameHash = true,
  }) => _snapshots.saveSnapshot(
    project,
    reason: reason,
    skipIfSameHash: skipIfSameHash,
  );

  /// 后台留底失败不影响正常保存和云端同步。
  Future<void> _snapshotQuietly(
    MindMapProject? project, {
    MindMapProject? incoming,
  }) async {
    if (project == null) return;
    try {
      if (incoming != null &&
          computeProjectSemanticHash(project) ==
              computeProjectSemanticHash(incoming)) {
        return;
      }
      await recordProjectSnapshot(
        project,
        reason: incoming == null ? '自动快照' : '同步覆盖前',
      );
    } catch (_) {
      // 手动恢复使用强制快照，失败时会向调用方报告。
    }
  }

  Future<bool> restoreProjectSnapshot(
    String snapshotId, {
    String? projectId,
  }) async {
    final id = projectId ?? _activeProject?.id;
    if (id == null || isViewingSharedProject) return false;
    return _withProjectWriteLock(id, () async {
      final record = await loadProjectSnapshotRecord(id, snapshotId);
      final restored = record?.toProject();
      if (restored == null || restored.id != id) return false;
      final current = await loadProjectSnapshot(id);
      if (current == null) return false;
      final backup = await recordProjectSnapshot(
        current,
        reason: '恢复前兜底',
        skipIfSameHash: false,
      );
      if (backup == null) return false;
      final next = restored.copyWith(updatedAt: DateTime.now().toUtc());
      if (_activeProject?.id == id) {
        if (!identical(current, _activeProject)) return false;
        editingNodeId = null;
        editingReplaceInitialText = null;
        _drillDownRootId = null;
        _pendingAiReview = null;
        _setSingleSelectionInternal(next.rootNodeId);
        _commitMutation(next, restoringSnapshot: true);
        await flushSave();
        return !_hasDirtyChanges;
      }
      await _storage.saveProject(next);
      _projectPreviewCache.remove(id);
      _nonActiveDeliverablesCache.remove(id);
      GlobalSearchService.invalidateProjectCache(this, id);
      _index = _index.copyWith(
        projects: [
          for (final item in _index.projects)
            if (item.id == id)
              item.copyWith(
                name: next.name,
                updatedAt: next.updatedAt,
                nodeCount: next.nodes.length,
              )
            else
              item,
        ],
      );
      await _saveIndexSerialized();
      _bumpRevisionAndPublish('project_updated', projectId: id);
      _safeNotify();
      return true;
    });
  }

  /// 从指定历史快照按所选画布/分支/节点选择性恢复到目标项目。
  ///
  /// 恢复前会强制留存一份「部分恢复前兜底」快照；若目标为当前活动项目，
  /// 将通过 `_commitMutation` 提交变更以保留撤销栈，支持一步撤销回恢复前状态。
  Future<SelectiveMergeResult?> restoreProjectSnapshotSelectively(
    String snapshotId,
    SelectiveMergeSelection selection, {
    String? projectId,
  }) async {
    final id = projectId ?? _activeProject?.id;
    if (id == null || isViewingSharedProject) return null;
    return _withProjectWriteLock(id, () async {
      final record = await loadProjectSnapshotRecord(id, snapshotId);
      final snapshot = record?.toProject();
      if (snapshot == null || snapshot.id != id) return null;
      final current = await loadProjectSnapshot(id);
      if (current == null) return null;
      final backup = await recordProjectSnapshot(
        current,
        reason: '部分恢复前兜底',
        skipIfSameHash: false,
      );
      if (backup == null) return null;

      final mergeResult = SelectiveDiffMergeEngine.merge(
        base: current,
        incoming: snapshot,
        selection: selection,
      );
      final next = mergeResult.project.copyWith(
        updatedAt: DateTime.now().toUtc(),
      );

      if (_activeProject?.id == id) {
        if (!identical(current, _activeProject)) return null;
        editingNodeId = null;
        editingReplaceInitialText = null;
        _pendingAiReview = null;
        if (_drillDownRootId != null &&
            !next.nodes.containsKey(_drillDownRootId)) {
          _drillDownRootId = null;
        }
        final nextSelected = selectedNodeId != null &&
                next.nodes.containsKey(selectedNodeId)
            ? selectedNodeId!
            : next.rootNodeId;
        _setSingleSelectionInternal(nextSelected);
        _commitMutation(next, restoringSnapshot: true);
        await flushSave();
        return _hasDirtyChanges ? null : mergeResult;
      }

      await _storage.saveProject(next);
      _projectPreviewCache.remove(id);
      _nonActiveDeliverablesCache.remove(id);
      GlobalSearchService.invalidateProjectCache(this, id);
      _index = _index.copyWith(
        projects: [
          for (final item in _index.projects)
            if (item.id == id)
              item.copyWith(
                name: next.name,
                updatedAt: next.updatedAt,
                nodeCount: next.nodes.length,
              )
            else
              item,
        ],
      );
      await _saveIndexSerialized();
      _bumpRevisionAndPublish('project_updated', projectId: id);
      _safeNotify();
      return mergeResult;
    });
  }

  Future<void> prepareWorkspaceRestore() async {
    if (isViewingSharedProject) throw StateError('请先退出分享预览');
    await flushSave(scheduleAutoSync: false);
    if (_hasDirtyChanges) throw StateError(lastSaveError ?? '当前项目尚未保存');
  }

  /// 备份包含回收站状态，重新选取可打开的项目并清理旧画布缓存。
  Future<void> reloadWorkspaceFromStorage({String? preferredProjectId}) async {
    final loaded = await _storage.loadIndex();
    final active = loaded.projects.where((item) => item.isActive);
    final id =
        active.where((item) => item.id == preferredProjectId).firstOrNull?.id ??
        active
            .where((item) => item.id == loaded.lastActiveProjectId)
            .firstOrNull
            ?.id ??
        active.firstOrNull?.id;
    final project = id == null ? null : await _storage.loadProject(id);
    if (project == null && id != null) throw StateError('无法读取恢复后的活动项目');
    if (_hasDirtyChanges) throw StateError('恢复期间项目发生编辑，请保存后重新加载');
    _index = loaded;
    _projectPreviewCache.clear();
    _nonActiveDeliverablesCache.clear();
    GlobalSearchService.clearCache(this);
    _activeProject = project;
    editingNodeId = null;
    editingReplaceInitialText = null;
    _drillDownRootId = null;
    _pendingAiReview = null;
    _clearUndoAndSheetStacks();
    _clearInMemoryChatCache();
    if (project == null) {
      await _persistNewProject(
        MindMapProject.createEmpty(
          id: 'proj_${_uuid.v4().substring(0, 8)}',
          name: '我的第一个项目',
        ),
        switchToIt: true,
      );
    } else {
      _setSingleSelectionInternal(project.rootNodeId);
      _bumpRevisionAndPublish('project_updated', projectId: project.id);
    }
    _safeNotify();
  }

  final AiService _aiService;
  final HarnessBridgeService _harnessBridge;
  final GitHubSyncService _githubSyncService;
  final bool persistAppearance;
  final bool enableLocalBridge;

  ProjectIndex _index = ProjectIndex();
  MindMapProject? _activeProject;

  String? selectedNodeId;
  String? _selectionAnchorId;
  final Set<String> _selectedNodeIds = <String>{};
  String? editingNodeId;
  String? editingReplaceInitialText;
  bool isFocusBranchMode = false;
  String? _drillDownRootId;
  Set<String> _searchHighlightedNodeIds = const <String>{};
  String? _searchActiveMatchId;

  String? get drillDownRootId {
    final id = _drillDownRootId;
    if (id == null) return null;
    final project = _activeProject;
    if (project == null ||
        id == project.rootNodeId ||
        !project.nodes.containsKey(id)) {
      return null;
    }
    return id;
  }

  bool get isDrilledDown => drillDownRootId != null;
  Set<String> get searchHighlightedNodeIds => _searchHighlightedNodeIds;
  String? get searchActiveMatchId => _searchActiveMatchId;
  ThemeMode themeMode = ThemeMode.light;
  SurfaceStyle _surfaceStyle = SurfaceStyle.expressive;
  bool _tactileMotionEnabled = true;
  bool _aiCanvasEffectsEnabled = true;
  bool _singleCharTypeToEditEnabled = true;
  CanvasWheelMode _canvasWheelMode = CanvasWheelMode.zoom;
  CanvasBlankDoubleClickAction _canvasBlankDoubleClickAction =
      CanvasBlankDoubleClickAction.createFloatingNode;
  bool _trayKeepAliveEnabled = true;
  int _aiCanvasEffectSeq = 0;
  final ValueNotifier<AiCanvasEffectEvent?> _aiCanvasEffect =
      ValueNotifier<AiCanvasEffectEvent?>(null);
  final ValueNotifier<Set<String>> _aiThinkingNodeIds =
      ValueNotifier<Set<String>>(const <String>{});
  AetherDensity _density = AetherDensity.standard;
  Color _accentSeed = _defaultAccentSeed;
  double _uiScale = 1.0;
  AiConfig _aiConfig;
  bool _isAiGeneratingMap = false;
  final Set<String> _aiDecomposingKeys = <String>{};
  final Set<String> _aiChatSendingKeys = <String>{};
  final Map<String, AiStreamingDraft> _aiStreamingDrafts =
      <String, AiStreamingDraft>{};
  final Map<String, AiCancellationToken> _aiCancelTokens =
      <String, AiCancellationToken>{};
  final BoundedLruCache<String, AiContextBundle> _aiContextPreviewCache =
      BoundedLruCache<String, AiContextBundle>(maxEntries: 16);
  AiContextScope _aiContextScope = AiContextScope.nodeOnly;
  bool _aiFetchWebLinks = false;
  final Set<String> _aiExcludedSourceIds = <String>{};
  AiPendingReviewSession? _pendingAiReview;
  MindMapProject? _sharedPreviewBackupProject;
  String? _sharedPreviewBackupSelectedNodeId;
  String? _sharedPreviewShareId;
  DateTime? _sharedPreviewExpiresAt;
  List<MindMapProject> _sharedPreviewBackupUndo = const <MindMapProject>[];
  List<MindMapProject> _sharedPreviewBackupRedo = const <MindMapProject>[];
  Map<String, List<MindMapProject>> _sharedPreviewBackupSheetUndo =
      const <String, List<MindMapProject>>{};
  Map<String, List<MindMapProject>> _sharedPreviewBackupSheetRedo =
      const <String, List<MindMapProject>>{};
  bool _sharedPreviewBackupDirty = false;
  final Map<String, List<ChatMessage>> _nodeChats =
      <String, List<ChatMessage>>{};
  final Set<String> _loadedChatKeys = <String>{};
  final Map<String, ({DateTime updatedAt, List<DeliverableSummaryItem> items})>
      _nonActiveDeliverablesCache =
      <String, ({DateTime updatedAt, List<DeliverableSummaryItem> items})>{};
  final BoundedLruCache<String, ({DateTime updatedAt, MindMapProject project})>
      _projectPreviewCache =
      BoundedLruCache<String, ({DateTime updatedAt, MindMapProject project})>(
        maxEntries: 24,
      );
  bool _mcpEnabled = true;
  int _mcpPort = HarnessBridgeService.defaultPort;
  final String _bridgeBootId = 'boot_${_uuid.v4().substring(0, 8)}';
  int _bridgeRevision = 1;
  final Map<String, int> _projectRevisions = <String, int>{};
  final Map<String, Future<void>> _projectWriteLocks = <String, Future<void>>{};
  Future<void>? _indexWriteLock;
  bool _onboardingCompleted;
  bool _inspectorNotePreview = false;
  StartupViewMode _startupView = StartupViewMode.lastProject;
  ProjectSortOrder _projectHomeSortOrder = ProjectSortOrder.updatedDesc;
  bool _workspaceMinimapVisible = false;
  bool _workspaceLeftSidebarVisible = false;
  bool _workspaceInspectorVisible = false;
  List<NodeTemplate> _customTemplates = const <NodeTemplate>[];
  GitHubSyncConfig _githubSyncConfig = const GitHubSyncConfig();
  GitHubPushResult? _pendingSyncConflict;
  Timer? _autoSyncTimer;
  final Set<String> _uploadingOnlineFileNodeIds = <String>{};
  final Map<String, String> _webFileMemoryKeysByRefId = <String, String>{};
  List<ShareLinkRecord> _shareLinkRecords = const <ShareLinkRecord>[];
  List<SyncAuditEntry> _syncAuditLog = const <SyncAuditEntry>[];
  DateTime? _lastAutoResumePullAt;
  Future<GitHubPushResult>? _inFlightCloudPush;
  bool _pendingSaveSkipAutoSync = false;

  List<SyncAuditEntry> get syncAuditLog =>
      List<SyncAuditEntry>.unmodifiable(_syncAuditLog);
  bool get hasPendingAutoSyncPush => _autoSyncTimer?.isActive == true;
  bool get hasUnpushedActiveProjectChanges {
    final active = _activeProject;
    if (active == null ||
        isViewingSharedProject ||
        !_githubSyncConfig.enabled ||
        !_githubSyncConfig.isConfigured) {
      return false;
    }
    if (_hasDirtyChanges || hasPendingAutoSyncPush) return true;
    final baselineHash = _githubSyncConfig.syncedContentHashes[active.id];
    if (baselineHash == null || baselineHash.isEmpty) {
      return !_githubSyncConfig.remoteShas.containsKey(active.id);
    }
    return _semanticHashOf(active) != baselineHash;
  }

  MindMapProject? _lastHashedProject;
  String? _lastHashedProjectValue;

  String _semanticHashOf(MindMapProject project) {
    if (identical(_lastHashedProject, project) &&
        _lastHashedProjectValue != null) {
      return _lastHashedProjectValue!;
    }
    final hash = computeProjectSemanticHash(project);
    _lastHashedProject = project;
    _lastHashedProjectValue = hash;
    return hash;
  }

  List<ShareLinkRecord> get shareLinkRecords =>
      List<ShareLinkRecord>.unmodifiable(_shareLinkRecords);
  int get activeShareLinkCount {
    final now = DateTime.now();
    return _shareLinkRecords.where((r) => r.isActiveAt(now)).length;
  }

  List<ShareLinkRecord> shareLinkRecordsForProject(String projectId) =>
      _shareLinkRecords
          .where((r) => r.projectId == projectId)
          .toList(growable: false);

  GitHubSyncConfig get githubSyncConfig => _githubSyncConfig;
  bool get _isSyncingGitHub => _isSyncingGitHubNotifier.value;
  bool get isSyncingGitHub => _isSyncingGitHubNotifier.value;
  GitHubPushResult? get pendingSyncConflict => _pendingSyncConflict;
  bool get _hasPendingSyncConflict => _pendingSyncConflict != null;
  bool get hasPendingSyncConflict => _pendingSyncConflict != null;
  bool isUploadingOnlineFile(String nodeId) =>
      _uploadingOnlineFileNodeIds.contains(nodeId);

  /// 记录 Web 端新选取文件对应的内存字节缓存键（按 `AttachmentRef.id` 索引，不污染导图 JSON）。
  void registerWebFileMemoryKey(String refId, String memoryKey) {
    if (refId.trim().isEmpty || memoryKey.trim().isEmpty) return;
    _webFileMemoryKeysByRefId[refId.trim()] = memoryKey.trim();
  }

  List<NodeTemplate> get customTemplates =>
      List<NodeTemplate>.unmodifiable(_customTemplates);

  bool isLoading = true;
  bool get isSaving => _isSavingNotifier.value;
  bool _hasDirtyChanges = false;
  bool _disposed = false;
  Future<void>? _inFlightSave;
  String? lastSaveError;
  DateTime? lastSavedAt;
  String storageDescription = '';

  final List<MindMapProject> _undoStack = <MindMapProject>[];
  final List<MindMapProject> _redoStack = <MindMapProject>[];
  final Map<String, List<MindMapProject>> _sheetUndoStacks =
      <String, List<MindMapProject>>{};
  final Map<String, List<MindMapProject>> _sheetRedoStacks =
      <String, List<MindMapProject>>{};
  final List<String> recentColors = <String>[];
  NodeStyle? _copiedNodeStyle;

  NodeStyle? get copiedNodeStyle => _copiedNodeStyle;
  bool get hasCopiedNodeStyle => _copiedNodeStyle != null;

  /// 仅供根部主题与光影监听，避免选中节点/拖拽画布时触发 MaterialApp 整棵重建。
  final ValueNotifier<int> appearanceRevision = ValueNotifier<int>(0);

  /// 仅供整体界面缩放监听，拖动缩放滑块时只做轻量矩阵变换，零主题重建。
  final ValueNotifier<double> uiScaleListenable = ValueNotifier<double>(1.0);

  /// 仅供 AI 流式草稿、本地保存状态与 GitHub 同步状态监听，避免触发画布整树重建。
  final ValueNotifier<int> _aiStreamingDraftsRevision = ValueNotifier<int>(0);
  ValueListenable<int> get aiStreamingDraftsRevision =>
      _aiStreamingDraftsRevision;

  final ValueNotifier<bool> _isSavingNotifier = ValueNotifier<bool>(false);
  ValueListenable<bool> get isSavingListenable => _isSavingNotifier;

  final ValueNotifier<bool> _isSyncingGitHubNotifier =
      ValueNotifier<bool>(false);
  ValueListenable<bool> get isSyncingGitHubListenable =>
      _isSyncingGitHubNotifier;

  Timer? _appearanceSaveTimer;
  Future<void>? _appearanceLoadFuture;
  Future<void> _appearanceSaveChain = Future<void>.value();
  bool _webEphemeralCredentials = false;
  String? _credentialStorageWarning;
  int _credentialWarningRevision = 0;
  bool _hadStoredAiSecret = false;
  bool _hadStoredGitHubSecret = false;
  bool _hadStoredShareSecret = false;
  bool _aiSecretReadFailed = false;
  bool _githubSecretReadFailed = false;
  bool _shareSecretReadFailed = false;
  bool _aiSecretDirtyInSession = false;
  bool _githubSecretDirtyInSession = false;
  bool _shareSecretDirtyInSession = false;

  MindMapProject? _freeDragStartSnapshot;
  String? _freeDragNodeId;
  Map<String, Offset> _freeDragOrigins = const <String, Offset>{};
  Offset _freeDragAccumulatedDelta = Offset.zero;
  bool _freeDragActivated = false;
  Timer? _saveTimer;

  List<_CopiedNodeTree> _copiedSubtrees = const <_CopiedNodeTree>[];
  String? _lastCopiedPlainText;

  bool get isDisposed => _disposed;
  bool get usesEphemeralCredentialStore => _credentialStore.isEphemeral;
  bool get webEphemeralCredentials => _webEphemeralCredentials;
  String? get credentialStorageWarning => _credentialStorageWarning;
  int get credentialWarningRevision => _credentialWarningRevision;
  SurfaceStyle get surfaceStyle => _surfaceStyle;
  bool get tactileMotionEnabled => _tactileMotionEnabled;
  bool get aiCanvasEffectsEnabled => _aiCanvasEffectsEnabled;
  bool get singleCharTypeToEditEnabled => _singleCharTypeToEditEnabled;
  CanvasWheelMode get canvasWheelMode => _canvasWheelMode;
  CanvasBlankDoubleClickAction get canvasBlankDoubleClickAction =>
      _canvasBlankDoubleClickAction;
  bool get trayKeepAliveEnabled => _trayKeepAliveEnabled;

  /// 退入系统托盘后台保活前主动释放非必需内存缓存与撤销栈（保留活动项目、索引与本地 MCP 服务）。
  Future<void> releaseMemoryForBackgroundTray() async {
    if (_disposed) return;
    await flushSave(scheduleAutoSync: false);
    _projectPreviewCache.clear();
    _nonActiveDeliverablesCache.clear();
    GlobalSearchService.clearCache(this);
    _clearUndoAndSheetStacks();
    _copiedSubtrees = const <_CopiedNodeTree>[];
    _lastCopiedPlainText = null;
    _lastHashedProject = null;
    _lastHashedProjectValue = null;
  }
  ValueListenable<AiCanvasEffectEvent?> get aiCanvasEffectListenable =>
      _aiCanvasEffect;
  ValueListenable<Set<String>> get aiThinkingNodeIdsListenable =>
      _aiThinkingNodeIds;

  /// 更新处于 AI 思考 / 读取中的节点集合（仅通知独立动效层，不触发整页重建）。
  void setNodeAiThinking(String nodeId, bool thinking) {
    if (_disposed || nodeId.trim().isEmpty) return;
    final current = _aiThinkingNodeIds.value;
    if (thinking) {
      if (current.contains(nodeId)) return;
      _aiThinkingNodeIds.value = Set<String>.unmodifiable(<String>{
        ...current,
        nodeId,
      });
    } else {
      if (!current.contains(nodeId)) return;
      final next = Set<String>.of(current)..remove(nodeId);
      _aiThinkingNodeIds.value = Set<String>.unmodifiable(next);
    }
  }

  /// 发射一次 AI / MCP 画布协作动效事件（仅作用于当前活动画布，不污染撤销栈与 `notifyListeners`）。
  void emitAiCanvasEffect({
    required AiCanvasEffectKind kind,
    required List<String> nodeIds,
    String? parentNodeId,
    String? projectId,
    String? sheetId,
    String sourceLabel = 'AI 助手',
    String? actionSummary,
    bool isFromMcp = false,
    bool isCompletion = false,
  }) {
    if (_disposed || !_aiCanvasEffectsEnabled || nodeIds.isEmpty) return;
    final active = _activeProject;
    if (active == null) return;
    final targetProjectId = projectId ?? active.id;
    final targetSheetId = sheetId ?? active.activeSheetId;
    if (targetProjectId != active.id || targetSheetId != active.activeSheetId) {
      return;
    }
    _aiCanvasEffect.value = AiCanvasEffectEvent(
      id: ++_aiCanvasEffectSeq,
      kind: kind,
      projectId: targetProjectId,
      sheetId: targetSheetId,
      parentNodeId: parentNodeId,
      nodeIds: List<String>.unmodifiable(nodeIds),
      sourceLabel: sourceLabel,
      actionSummary: actionSummary,
      isFromMcp: isFromMcp,
      isCompletion: isCompletion,
    );
  }
  AetherDensity get density => _density;
  Color get accentSeed => _accentSeed;
  double get uiScale => _uiScale;
  AiConfig get aiConfig => _aiConfig;
  bool get isAiConfigured => _aiConfig.isConfigured;
  bool get isAiGeneratingMap => _isAiGeneratingMap;
  AiContextScope get aiContextScope => _aiContextScope;
  bool get aiFetchWebLinks => _aiFetchWebLinks;
  Set<String> get aiExcludedSourceIds =>
      Set<String>.unmodifiable(_aiExcludedSourceIds);
  AiPendingReviewSession? get pendingAiReview =>
      (_pendingAiReview != null &&
              _pendingAiReview!.projectId == _activeProject?.id &&
              _pendingAiReview!.sheetId == _activeProject?.activeSheetId)
          ? _pendingAiReview
          : null;
  bool get hasPendingAiReview => pendingAiReview != null;
  bool isPendingAiNode(String nodeId) =>
      pendingAiReview?.pendingNodeIds.contains(nodeId) ?? false;
  bool isPendingAiNodeKept(String nodeId) =>
      pendingAiReview?.keptNodeIds.contains(nodeId) ?? false;
  AiStreamingDraft? nodeChatStreamingDraft(String nodeId) =>
      _aiStreamingDrafts[_activeChatKey(nodeId)];
  AiContextBundle? cachedAiContextBundle(String nodeId) =>
      _aiContextPreviewCache.get(_activeChatKey(nodeId));
  bool get isViewingSharedProject => _sharedPreviewShareId != null;
  String? get sharedPreviewShareId => _sharedPreviewShareId;
  DateTime? get sharedPreviewExpiresAt => _sharedPreviewExpiresAt;
  bool get supportsLocalMcpServer => _harnessBridge.supportsLocalServer;
  bool get supportsHarnessJumpBack =>
      enableLocalBridge && _harnessBridge.supportsJumpBack;
  bool get mcpServerEnabled => _mcpEnabled;
  bool get hasCompletedOnboarding => _onboardingCompleted;
  bool get inspectorNotePreview => _inspectorNotePreview;
  StartupViewMode get startupView => _startupView;
  ProjectSortOrder get projectHomeSortOrder => _projectHomeSortOrder;
  bool get workspaceMinimapVisible => _workspaceMinimapVisible;
  bool get workspaceLeftSidebarVisible => _workspaceLeftSidebarVisible;
  bool get workspaceInspectorVisible => _workspaceInspectorVisible;
  int get mcpConfiguredPort => _mcpPort;
  int get mcpActivePort => _harnessBridge.activePort;
  String get bridgeBootId => _bridgeBootId;
  int get bridgeRevision => _bridgeRevision;
  int projectRevisionOf(String projectId) => _projectRevisions[projectId] ?? 1;
  HarnessServerState get mcpServerState => _harnessBridge.state;
  String? get mcpServerError => _harnessBridge.lastError;
  String get mcpEndpointUrl => _harnessBridge.mcpEndpointUrl;
  String get hookBaseUrl => _harnessBridge.hookBaseUrl;
  bool get hasInternalClipboard => _copiedSubtrees.isNotEmpty;
  String? get lastCopiedPlainText => _lastCopiedPlainText;

  ProjectIndex get index => _index;
  ProjectSummary? findProjectSummary(String projectId) {
    for (final p in _index.projects) {
      if (p.id == projectId) return p;
    }
    return null;
  }

  List<ProjectSummary> get allProjects => _index.projects;
  List<ProjectSummary> get projects =>
      _index.projects.where((p) => p.isActive).toList(growable: false);
  List<ProjectSummary> get starredProjects => _index.projects
      .where((p) => p.isActive && p.isStarred)
      .toList(growable: false);
  List<ProjectSummary> get trashedProjects {
    final list = _index.projects.where((p) => p.isTrashed).toList();
    list.sort(
      (a, b) => (b.trashedAt ?? b.updatedAt)
          .compareTo(a.trashedAt ?? a.updatedAt),
    );
    return list;
  }

  MindMapProject? get activeProject => _activeProject;
  bool get isActiveProjectTutorial =>
      _activeProject?.id == TutorialProjectFactory.tutorialProjectId;
  bool get isEditing => editingNodeId != null;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  LayoutMode get layoutMode => _activeProject?.layoutMode ?? LayoutMode.auto;

  String _activeChatKey(String nodeId) {
    final project = _activeProject;
    return project == null ? nodeId : chatStorageKey(project.id, nodeId);
  }

  bool isAiDecomposingNode(String nodeId) =>
      _aiDecomposingKeys.contains(_activeChatKey(nodeId));

  bool isNodeChatSending(String nodeId) =>
      _aiChatSendingKeys.contains(_activeChatKey(nodeId));

  List<ChatMessage> nodeChatMessages(String nodeId) =>
      List<ChatMessage>.unmodifiable(
        _nodeChats[_activeChatKey(nodeId)] ?? const <ChatMessage>[],
      );

  MindNode? get selectedNode {
    final project = _activeProject;
    final id = selectedNodeId;
    if (project == null || id == null) return null;
    return project.nodes[id];
  }

  Set<String> get selectedNodeIds => Set<String>.unmodifiable(_selectedNodeIds);

  int get selectedCount => _selectedNodeIds.isNotEmpty
      ? _selectedNodeIds.length
      : (selectedNodeId != null ? 1 : 0);

  bool isNodeSelected(String nodeId) =>
      selectedNodeId == nodeId || _selectedNodeIds.contains(nodeId);

  void _setSingleSelectionInternal(String? nodeId) {
    selectedNodeId = nodeId;
    _selectionAnchorId = nodeId;
    _selectedNodeIds
      ..clear()
      ..addAll(nodeId == null ? const <String>[] : <String>[nodeId]);
  }

  /// 返回批量操作的目标节点 ID 列表：多选且目标在选区内时作用于全部选中节点，否则仅作用于单个节点。
  List<String> _resolveBatchTargetIds(String primaryId) {
    final project = _activeProject;
    if (project == null) return const <String>[];
    if (selectedCount > 1 && isNodeSelected(primaryId)) {
      return _selectedNodeIds.where(project.nodes.containsKey).toList();
    }
    return project.nodes.containsKey(primaryId)
        ? <String>[primaryId]
        : const <String>[];
  }

  bool get hasAnyFreePositionedNodes {
    final project = _activeProject;
    if (project == null) return false;
    return project.nodes.values.any((node) => node.isFreePositioned);
  }

  void _clearInMemoryChatCache() {
    _nodeChats.clear();
    _loadedChatKeys.clear();
    _aiContextPreviewCache.clear();
  }

  void _swapSheetUndoStacks(String fromSheetId, String toSheetId) {
    if (fromSheetId == toSheetId) return;
    _sheetUndoStacks[fromSheetId] = List<MindMapProject>.from(_undoStack);
    _sheetRedoStacks[fromSheetId] = List<MindMapProject>.from(_redoStack);
    _undoStack
      ..clear()
      ..addAll(_sheetUndoStacks.remove(toSheetId) ?? const <MindMapProject>[]);
    _redoStack
      ..clear()
      ..addAll(_sheetRedoStacks.remove(toSheetId) ?? const <MindMapProject>[]);
  }

  void _clearUndoAndSheetStacks() {
    _undoStack.clear();
    _redoStack.clear();
    _sheetUndoStacks.clear();
    _sheetRedoStacks.clear();
  }

  void _clearSharedPreviewState() {
    _sharedPreviewBackupProject = null;
    _sharedPreviewBackupSelectedNodeId = null;
    _sharedPreviewShareId = null;
    _sharedPreviewExpiresAt = null;
    _sharedPreviewBackupUndo = const <MindMapProject>[];
    _sharedPreviewBackupRedo = const <MindMapProject>[];
    _sharedPreviewBackupSheetUndo = const <String, List<MindMapProject>>{};
    _sharedPreviewBackupSheetRedo = const <String, List<MindMapProject>>{};
    _sharedPreviewBackupDirty = false;
  }

  Future<void> _leaveSharedPreviewIfNeeded({
    bool persistBackupIfDirty = true,
  }) async {
    if (!isViewingSharedProject) return;
    final backupProject = _sharedPreviewBackupProject;
    final backupDirty = _sharedPreviewBackupDirty;
    if (persistBackupIfDirty && backupDirty && backupProject != null) {
      await _storage.saveProject(backupProject);
      _projectPreviewCache.put(backupProject.id, (
        updatedAt: backupProject.updatedAt,
        project: backupProject,
      ));
      final updatedList = _index.projects.map((summary) {
        if (summary.id != backupProject.id) return summary;
        return summary.copyWith(
          name: backupProject.name,
          updatedAt: backupProject.updatedAt,
          nodeCount: backupProject.nodes.length,
        );
      }).toList();
      _index = _index.copyWith(
        lastActiveProjectId: backupProject.id,
        projects: updatedList,
      );
      await _saveIndexSerialized();
    }
    _clearSharedPreviewState();
    _saveTimer?.cancel();
    _saveTimer = null;
    _hasDirtyChanges = false;
  }

  /// 进入只读/临时分享预览模式：备份当前用户项目与撤销栈，期间禁止写盘与云同步。
  void enterSharedPreviewMode({
    required MindMapProject sharedProject,
    required String shareId,
    DateTime? expiresAt,
  }) {
    if (!isViewingSharedProject) {
      _sharedPreviewBackupProject = _activeProject;
      _sharedPreviewBackupSelectedNodeId = selectedNodeId;
      _sharedPreviewBackupUndo = List<MindMapProject>.from(_undoStack);
      _sharedPreviewBackupRedo = List<MindMapProject>.from(_redoStack);
      _sharedPreviewBackupSheetUndo = <String, List<MindMapProject>>{
        for (final entry in _sheetUndoStacks.entries)
          entry.key: List<MindMapProject>.from(entry.value),
      };
      _sharedPreviewBackupSheetRedo = <String, List<MindMapProject>>{
        for (final entry in _sheetRedoStacks.entries)
          entry.key: List<MindMapProject>.from(entry.value),
      };
      _sharedPreviewBackupDirty = _hasDirtyChanges;
    }
    _saveTimer?.cancel();
    _saveTimer = null;
    _hasDirtyChanges = false;
    _sharedPreviewShareId = shareId;
    _sharedPreviewExpiresAt = expiresAt;
    _pendingAiReview = null;
    editingNodeId = null;
    editingReplaceInitialText = null;
    _drillDownRootId = null;
    _clearUndoAndSheetStacks();
    _activeProject = sharedProject;
    _setSingleSelectionInternal(sharedProject.rootNodeId);
    notifyListeners();
  }

  /// 将当前正在预览的分享项目深拷贝为自己的全新本地项目并切换打开。
  Future<MindMapProject?> saveSharedPreviewToMyExMind() async {
    if (!isViewingSharedProject || _activeProject == null) return null;
    final now = DateTime.now().toUtc();
    final newId = 'proj_${_uuid.v4().substring(0, 8)}';
    final cloned = MindMapProject.fromJson(_activeProject!.toJson()).copyWith(
      id: newId,
      createdAt: now,
      updatedAt: now,
    );
    await _leaveSharedPreviewIfNeeded();
    await _persistNewProject(cloned, switchToIt: true);
    _scheduleAutoGitHubSync();
    _bumpRevisionAndPublish(
      'project_switched',
      projectId: cloned.id,
      sheetId: cloned.activeSheetId,
      nodeId: cloned.rootNodeId,
    );
    notifyListeners();
    return cloned;
  }

  /// 退出分享预览模式，无损恢复进入前的本地项目、选区与撤销重做栈。
  void exitSharedPreviewMode() {
    if (!isViewingSharedProject) return;
    final backupProject = _sharedPreviewBackupProject;
    final backupSelected = _sharedPreviewBackupSelectedNodeId;
    final backupUndo = _sharedPreviewBackupUndo;
    final backupRedo = _sharedPreviewBackupRedo;
    final backupSheetUndo = _sharedPreviewBackupSheetUndo;
    final backupSheetRedo = _sharedPreviewBackupSheetRedo;
    final backupDirty = _sharedPreviewBackupDirty;
    _clearSharedPreviewState();
    _pendingAiReview = null;
    editingNodeId = null;
    editingReplaceInitialText = null;
    _drillDownRootId = null;
    _activeProject = backupProject;
    _undoStack
      ..clear()
      ..addAll(backupUndo);
    _redoStack
      ..clear()
      ..addAll(backupRedo);
    _sheetUndoStacks
      ..clear()
      ..addAll(backupSheetUndo);
    _sheetRedoStacks
      ..clear()
      ..addAll(backupSheetRedo);
    final restoredSelection = (backupSelected != null &&
            backupProject?.nodes.containsKey(backupSelected) == true)
        ? backupSelected
        : backupProject?.rootNodeId;
    _setSingleSelectionInternal(restoredSelection);
    if (backupDirty) {
      _scheduleSave();
    }
    notifyListeners();
  }

  Future<void> initialize() async {
    isLoading = true;
    notifyListeners();

    try {
      _appearanceLoadFuture = _loadAppearancePrefs();
      await _appearanceLoadFuture;
      storageDescription = await _storage.getStorageDescription();
      final loadedIndex = await _storage.loadIndex();
      _index = loadedIndex;

      final activeList = _index.projects.where((p) => p.isActive).toList();
      if (activeList.isEmpty) {
        final starter = MindMapProject.createStarter();
        await _persistNewProject(starter, switchToIt: true);
      } else {
        final preferredId = _index.lastActiveProjectId;
        final targetId = (preferredId != null &&
                activeList.any((p) => p.id == preferredId))
            ? preferredId
            : activeList.first.id;
        final loadedProject = await _storage.loadProject(targetId) ??
            await _storage.loadProject(activeList.first.id);
        if (loadedProject == null) {
          final starter = MindMapProject.createStarter();
          await _persistNewProject(starter, switchToIt: true);
        } else {
          _activeProject = loadedProject;
          _setSingleSelectionInternal(loadedProject.rootNodeId);
        }
      }

      if (enableLocalBridge && _mcpEnabled && _harnessBridge.supportsLocalServer) {
        await startLocalMcpServer();
      }
      unawaited(_runStartupGitHubSyncAndBackfill());
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _persistNewProject(
    MindMapProject project, {
    required bool switchToIt,
    bool isStarred = false,
  }) async {
    await _leaveSharedPreviewIfNeeded();
    await _storage.saveProject(project);
    _projectPreviewCache.put(project.id, (
      updatedAt: project.updatedAt,
      project: project,
    ));
    final summary = ProjectSummary(
      id: project.id,
      name: project.name,
      updatedAt: project.updatedAt,
      nodeCount: project.nodes.length,
      isStarred: isStarred,
    );
    final updatedProjects = <ProjectSummary>[
      ..._index.projects.where((p) => p.id != project.id),
      summary,
    ];
    _index = _index.copyWith(
      lastActiveProjectId:
          switchToIt ? project.id : _index.lastActiveProjectId,
      projects: updatedProjects,
    );
    await _saveIndexSerialized();
    if (switchToIt) {
      _activeProject = project;
      _setSingleSelectionInternal(project.rootNodeId);
      editingNodeId = null;
      editingReplaceInitialText = null;
      _drillDownRootId = null;
      _pendingAiReview = null;
      _clearUndoAndSheetStacks();
      _clearInMemoryChatCache();
    }
    lastSavedAt = DateTime.now();
  }

  /// 按需读取项目完整快照（供主页卡片实时绘制微缩矢量导图），基于 updatedAt 自动缓存。
  Future<MindMapProject?> loadProjectSnapshot(
    String projectId, {
    bool cachePreview = true,
  }) async {
    final active = _activeProject;
    if (active != null && active.id == projectId) {
      if (cachePreview) {
        _projectPreviewCache.put(projectId, (
          updatedAt: active.updatedAt,
          project: active,
        ));
      }
      return active;
    }
    ProjectSummary? summary;
    for (final p in _index.projects) {
      if (p.id == projectId) {
        summary = p;
        break;
      }
    }
    final cached = _projectPreviewCache.get(projectId);
    if (cached != null &&
        (summary == null || cached.updatedAt == summary.updatedAt)) {
      return cached.project;
    }
    final loaded = await _storage.loadProject(projectId);
    if (loaded != null && cachePreview) {
      _projectPreviewCache.put(projectId, (
        updatedAt: summary?.updatedAt ?? loaded.updatedAt,
        project: loaded,
      ));
    }
    return loaded;
  }

  /// 串行化对 `index.json` 的写入，并在持锁时始终写入最新 `_index` 快照。
  Future<T> _withIndexWriteLock<T>(Future<T> Function() action) async {
    final previous = _indexWriteLock;
    final completer = Completer<void>();
    final pending = completer.future;
    _indexWriteLock = pending;
    if (previous != null) {
      await previous;
    }
    try {
      return await action();
    } finally {
      completer.complete();
      if (identical(_indexWriteLock, pending)) {
        _indexWriteLock = null;
      }
    }
  }

  Future<void> _saveIndexSerialized() =>
      _withIndexWriteLock(() => _storage.saveIndex(_index));

  Future<void> switchProject(String projectId) async {
    if (_activeProject?.id == projectId) return;
    // Cover the entire load, not just writes queued before it began.
    await _withProjectWriteLock(projectId, () => _openStoredProject(projectId));
  }

  Future<void> _openStoredProject(String projectId) async {
    if (_activeProject?.id == projectId) return;
    if (isViewingSharedProject && _sharedPreviewBackupProject?.id == projectId) {
      await _leaveSharedPreviewIfNeeded();
    }
    final loaded = await _storage.loadProject(projectId);
    if (loaded == null) return;
    await _leaveSharedPreviewIfNeeded();
    // The outgoing canvas can still receive edits while storage is loading.
    await flushSave();
    if (_hasDirtyChanges && !isViewingSharedProject) {
      throw StateError(lastSaveError ?? '当前项目尚未保存，无法切换');
    }
    _activeProject = loaded;
    _projectPreviewCache.put(projectId, (
      updatedAt: loaded.updatedAt,
      project: loaded,
    ));
    _setSingleSelectionInternal(loaded.rootNodeId);
    editingNodeId = null;
    editingReplaceInitialText = null;
    _drillDownRootId = null;
    _pendingAiReview = null;
    _clearUndoAndSheetStacks();
    _clearInMemoryChatCache();
    final updatedProjects = _index.projects.map((p) {
      if (p.id == projectId) {
        return p.copyWith(
          name: loaded.name,
          updatedAt: loaded.updatedAt,
          nodeCount: loaded.nodes.length,
          trashedAt: null,
        );
      }
      return p;
    }).toList();
    _index = _index.copyWith(
      lastActiveProjectId: projectId,
      projects: updatedProjects,
    );
    await _saveIndexSerialized();
    _bumpRevisionAndPublish(
      'project_switched',
      projectId: loaded.id,
      sheetId: loaded.activeSheetId,
      nodeId: loaded.rootNodeId,
    );
    notifyListeners();
    unawaited(_runProjectSwitchSyncAndBackfill());
  }

  /// 打开内置「ExMind 交互式上手指南」教学项目；若 [reset] 为 true 或本地尚无有效副本，
  /// 则重新生成一份干净的示例导图并切换过去（已在回收站中的教学项目会自动恢复）。
  Future<void> openOrResetTutorialProject({bool reset = false}) async {
    await _leaveSharedPreviewIfNeeded();
    await flushSave();
    const tutorialId = TutorialProjectFactory.tutorialProjectId;
    final existingSummary = _index.projects
        .where((p) => p.id == tutorialId)
        .cast<ProjectSummary?>()
        .firstWhere((_) => true, orElse: () => null);

    if (!reset && existingSummary != null) {
      if (_activeProject?.id == tutorialId) {
        if (existingSummary.isTrashed) {
          final restored = _index.projects.map((p) {
            if (p.id == tutorialId) return p.copyWith(trashedAt: null);
            return p;
          }).toList();
          _index = _index.copyWith(projects: restored);
          await _saveIndexSerialized();
          notifyListeners();
        }
        return;
      }
      final loaded = await _storage.loadProject(tutorialId);
      if (loaded != null) {
        await switchProject(tutorialId);
        return;
      }
    }

    final tutorial = TutorialProjectFactory.create();
    _drillDownRootId = null;
    await _persistNewProject(
      tutorial,
      switchToIt: true,
      isStarred: existingSummary?.isStarred ?? false,
    );
    notifyListeners();
  }

  Future<void> createProject(String rawName) async {
    final name = rawName.trim().isEmpty ? '未命名项目' : rawName.trim();
    await _leaveSharedPreviewIfNeeded();
    await flushSave();
    final project = MindMapProject.createEmpty(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: name,
    );
    await _persistNewProject(project, switchToIt: true);
    notifyListeners();
  }

  /// 导入外部解析完成的思维导图项目（如 .xmind / Markdown / JSON）并立即切换打开。
  Future<void> importProject(MindMapProject project) async {
    await _leaveSharedPreviewIfNeeded();
    await flushSave();
    await _persistNewProject(project, switchToIt: true);
    notifyListeners();
  }

  /// 切换项目标星收藏状态（无需先打开该项目）。
  Future<void> toggleProjectStarred(String projectId) async {
    var changed = false;
    final updated = _index.projects.map((p) {
      if (p.id != projectId) return p;
      changed = true;
      return p.copyWith(isStarred: !p.isStarred);
    }).toList();
    if (!changed) return;
    _index = _index.copyWith(projects: updated);
    await _saveIndexSerialized();
    notifyListeners();
  }

  /// 复制任意项目的完整副本（保留所有画布、样式与节点内容，分配新 ID）。
  Future<MindMapProject?> duplicateProject(
    String projectId, {
    bool switchToIt = false,
  }) async {
    await flushSave();
    final source = await loadProjectSnapshot(projectId);
    if (source == null) return null;
    final now = DateTime.now().toUtc();
    final newId = 'proj_${_uuid.v4().substring(0, 8)}';
    final copyName = '${source.name} (副本)';
    final json = source.toJson();
    final cloned = MindMapProject.fromJson(json).copyWith(
      id: newId,
      name: copyName,
      createdAt: now,
      updatedAt: now,
    );
    await _persistNewProject(cloned, switchToIt: switchToIt);
    notifyListeners();
    return cloned;
  }

  Future<void> renameProject(String projectId, String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty) return;

    await _withProjectWriteLock(projectId, () async {
      final now = DateTime.now().toUtc();
      if (_activeProject?.id == projectId) {
        final project = _activeProject!;
        final root = project.nodes[project.rootNodeId];
        final updatedNodes = Map<String, MindNode>.from(project.nodes);
        if (root != null) {
          updatedNodes[root.id] = root.copyWith(
            title: name,
            updatedAt: now,
          );
        }
        _commitMutation(
          project.copyWith(
            name: name,
            nodes: updatedNodes,
            updatedAt: now,
          ),
        );
        await flushSave();
        return;
      }

      final loaded = await _storage.loadProject(projectId);
      if (loaded == null) return;
      final root = loaded.nodes[loaded.rootNodeId];
      final updatedNodes = Map<String, MindNode>.from(loaded.nodes);
      if (root != null) {
        updatedNodes[root.id] = root.copyWith(
          title: name,
          updatedAt: now,
        );
      }
      final renamed = loaded.copyWith(
        name: name,
        nodes: updatedNodes,
        updatedAt: now,
      );
      await _storage.saveProject(renamed);
      _projectPreviewCache.put(projectId, (updatedAt: now, project: renamed));
      _nonActiveDeliverablesCache.remove(projectId);
      GlobalSearchService.invalidateProjectCache(this, projectId);
      _bumpProjectRevision(projectId);
      final updatedList = _index.projects.map((p) {
        if (p.id != projectId) return p;
        return p.copyWith(
          name: name,
          updatedAt: now,
          nodeCount: renamed.nodes.length,
        );
      }).toList();
      _index = _index.copyWith(projects: updatedList);
      await _saveIndexSerialized();
      notifyListeners();
    });
  }

  /// 将项目移入回收站（可随时恢复；若移入的是当前活动项目或分享预览临时项目则自动切往其余活跃项目）。
  Future<void> moveProjectToTrash(String projectId) async {
    if (!_index.projects.any((p) => p.id == projectId)) return;
    await _leaveSharedPreviewIfNeeded();
    await flushSave();
    final now = DateTime.now().toUtc();
    var found = false;
    final updatedAll = _index.projects.map((p) {
      if (p.id != projectId) return p;
      found = true;
      return p.copyWith(trashedAt: now);
    }).toList();
    if (!found) return;

    final remainingActive = updatedAll.where((p) => p.isActive).toList();
    if (remainingActive.isEmpty) {
      _index = _index.copyWith(projects: updatedAll);
      final fresh = MindMapProject.createEmpty(
        id: 'proj_${_uuid.v4().substring(0, 8)}',
        name: '我的第一个项目',
      );
      await _persistNewProject(fresh, switchToIt: true);
      notifyListeners();
      return;
    }

    final needSwitch = _activeProject?.id == projectId ||
        !remainingActive.any((p) => p.id == _activeProject?.id);
    final nextId = needSwitch
        ? remainingActive.first.id
        : (_activeProject?.id ?? remainingActive.first.id);
    _index = _index.copyWith(
      lastActiveProjectId: nextId,
      projects: updatedAll,
    );
    await _saveIndexSerialized();

    if (needSwitch) {
      final loaded = await _storage.loadProject(nextId);
      _activeProject = loaded;
      _setSingleSelectionInternal(loaded?.rootNodeId);
      editingNodeId = null;
      editingReplaceInitialText = null;
      _drillDownRootId = null;
      _pendingAiReview = null;
      _clearUndoAndSheetStacks();
      _clearInMemoryChatCache();
    }
    notifyListeners();
  }

  /// 从回收站恢复项目至活跃工作空间。
  Future<void> restoreProjectFromTrash(String projectId) async {
    var changed = false;
    final updated = _index.projects.map((p) {
      if (p.id != projectId || !p.isTrashed) return p;
      changed = true;
      return p.copyWith(trashedAt: null);
    }).toList();
    if (!changed) return;
    _index = _index.copyWith(projects: updated);
    await _saveIndexSerialized();
    notifyListeners();
  }

  /// 清空回收站中全部软删除项目及其聊天数据。
  Future<int> emptyTrash() async {
    final ids = trashedProjects.map((p) => p.id).toList();
    if (ids.isEmpty) return 0;
    for (final id in ids) {
      await deleteProject(id);
    }
    return ids.length;
  }

  Future<void> deleteProject(String projectId) async {
    await _withProjectWriteLock(projectId, () async {
      await _leaveSharedPreviewIfNeeded();
      await flushSave();
      final deletingProject = _activeProject?.id == projectId
          ? _activeProject
          : await _storage.loadProject(projectId);
      final deletingNodeIds = <String>{
        if (deletingProject != null)
          for (final sheet in deletingProject.resolvedSheets)
            ...sheet.nodes.keys,
      }.toList();
      await _storage.deleteProject(projectId);
      await _storage.deleteProjectChats(projectId, deletingNodeIds);
      _lastAutomaticSnapshot.remove(projectId);
      await _snapshots.deleteProjectSnapshots(projectId);
      _nodeChats.removeWhere((key, _) => key.startsWith('${projectId}__'));
      _loadedChatKeys.removeWhere((key) => key.startsWith('${projectId}__'));
      _projectPreviewCache.remove(projectId);
      _nonActiveDeliverablesCache.remove(projectId);
      GlobalSearchService.invalidateProjectCache(this, projectId);

      final remaining =
          _index.projects.where((p) => p.id != projectId).toList();
      final remainingActive = remaining.where((p) => p.isActive).toList();
      if (remainingActive.isEmpty) {
        _index = _index.copyWith(projects: remaining);
        final fresh = MindMapProject.createEmpty(
          id: 'proj_${_uuid.v4().substring(0, 8)}',
          name: '我的第一个项目',
        );
        await _persistNewProject(fresh, switchToIt: true);
        notifyListeners();
        return;
      }

      final needSwitch = _activeProject?.id == projectId ||
          !remainingActive.any((p) => p.id == _activeProject?.id);
      final nextId = needSwitch
          ? remainingActive.first.id
          : (_activeProject?.id ?? remainingActive.first.id);
      _index = _index.copyWith(
        lastActiveProjectId: nextId,
        projects: remaining,
      );
      await _saveIndexSerialized();

      if (needSwitch) {
        final loaded = await _storage.loadProject(nextId);
        _activeProject = loaded;
        _setSingleSelectionInternal(loaded?.rootNodeId);
        editingNodeId = null;
        editingReplaceInitialText = null;
        _drillDownRootId = null;
        _pendingAiReview = null;
        _clearUndoAndSheetStacks();
        _clearInMemoryChatCache();
      }
      notifyListeners();
    });
  }

  void selectNode(String? nodeId) {
    final nextSet = nodeId == null ? const <String>{} : <String>{nodeId};
    if (selectedNodeId == nodeId &&
        _selectedNodeIds.length == nextSet.length &&
        _selectedNodeIds.containsAll(nextSet)) {
      return;
    }
    _setSingleSelectionInternal(nodeId);
    _bumpRevisionAndPublish(
      'selection_changed',
      projectId: _activeProject?.id,
      sheetId: _activeProject?.activeSheetId,
      nodeId: nodeId,
    );
    notifyListeners();
  }

  /// 清空当前所有节点选中状态（点击空白画布或按 Esc 时调用）。
  void clearSelection() {
    final hadEditing =
        editingNodeId != null || editingReplaceInitialText != null;
    final hadSelection = selectedNodeId != null || _selectedNodeIds.isNotEmpty;
    if (!hadEditing && !hadSelection) return;
    editingNodeId = null;
    editingReplaceInitialText = null;
    _setSingleSelectionInternal(null);
    notifyListeners();
  }

  /// 框选批量设置选中节点集合（若集合未变化则不触发重绘）。
  void setSelectedNodes(Set<String> nodeIds, {String? primaryId}) {
    final project = _activeProject;
    if (project == null) return;
    final valid = nodeIds.where(project.nodes.containsKey).toSet();
    final nextPrimary = primaryId != null && valid.contains(primaryId)
        ? primaryId
        : (selectedNodeId != null && valid.contains(selectedNodeId)
            ? selectedNodeId
            : (valid.isEmpty ? null : valid.first));

    if (selectedNodeId == nextPrimary &&
        _selectedNodeIds.length == valid.length &&
        _selectedNodeIds.containsAll(valid)) {
      return;
    }
    selectedNodeId = nextPrimary;
    _selectedNodeIds
      ..clear()
      ..addAll(valid);
    notifyListeners();
  }

  /// Ctrl/Cmd + 单击切换某个节点的选中态。
  void toggleNodeSelection(String nodeId) {
    final project = _activeProject;
    if (project == null || !project.nodes.containsKey(nodeId)) return;
    final next = Set<String>.from(_selectedNodeIds);
    if (selectedNodeId != null) next.add(selectedNodeId!);
    if (next.contains(nodeId)) {
      next.remove(nodeId);
      if (_selectionAnchorId == nodeId) {
        _selectionAnchorId = next.isEmpty ? null : next.last;
      }
      setSelectedNodes(next, primaryId: next.isEmpty ? null : next.last);
    } else {
      next.add(nodeId);
      _selectionAnchorId = nodeId;
      setSelectedNodes(next, primaryId: nodeId);
    }
  }

  /// Shift + 单击连续区间选择：同父级下选中连续同级区间，跨分支则按可见大纲顺序选中连续区间。
  void selectRangeToNode(String targetId) {
    final project = _activeProject;
    if (project == null || !project.nodes.containsKey(targetId)) return;
    final anchorId = _selectionAnchorId ?? selectedNodeId;
    if (anchorId == null || !project.nodes.containsKey(anchorId)) {
      selectNode(targetId);
      return;
    }
    if (anchorId == targetId) {
      selectNode(targetId);
      return;
    }

    final anchor = project.nodes[anchorId]!;
    final target = project.nodes[targetId]!;
    final range = <String>{};

    if (anchor.parentId != null && anchor.parentId == target.parentId) {
      final siblings =
          project.nodes[anchor.parentId!]?.childrenIds ?? const <String>[];
      final a = siblings.indexOf(anchorId);
      final b = siblings.indexOf(targetId);
      if (a >= 0 && b >= 0) {
        final start = a < b ? a : b;
        final end = a < b ? b : a;
        range.addAll(siblings.sublist(start, end + 1));
      }
    }

    if (range.isEmpty) {
      final order = <String>[];
      final visited = <String>{};
      void walk(String id) {
        if (!visited.add(id)) return;
        final n = project.nodes[id];
        if (n == null) return;
        order.add(id);
        if (n.isCollapsed) return;
        for (final cid in n.childrenIds) {
          walk(cid);
        }
      }

      final rootId =
          (drillDownRootId != null && project.nodes.containsKey(drillDownRootId))
              ? drillDownRootId!
              : project.rootNodeId;
      walk(rootId);
      final a = order.indexOf(anchorId);
      final b = order.indexOf(targetId);
      if (a >= 0 && b >= 0) {
        final start = a < b ? a : b;
        final end = a < b ? b : a;
        range.addAll(order.sublist(start, end + 1));
      } else {
        range.addAll(<String>[anchorId, targetId]);
      }
    }

    setSelectedNodes(range, primaryId: targetId);
  }

  /// Shift+↑/↓ 键盘连续扩选/缩回同级兄弟节点（保持选区锚点不变）。
  bool extendSiblingSelection(int delta) {
    final project = _activeProject;
    final focusId = selectedNodeId;
    if (project == null || focusId == null || delta == 0) return false;
    final focusNode = project.nodes[focusId];
    if (focusNode == null || focusNode.parentId == null) return false;
    final parent = project.nodes[focusNode.parentId!];
    if (parent == null) return false;

    final siblings =
        parent.childrenIds.where(project.nodes.containsKey).toList();
    if (siblings.length < 2) return false;

    final curIdx = siblings.indexOf(focusId);
    if (curIdx < 0) return false;

    if (_selectionAnchorId == null || !siblings.contains(_selectionAnchorId)) {
      _selectionAnchorId = focusId;
    }
    final anchorIdx = siblings.indexOf(_selectionAnchorId!);
    final nextIdx =
        (curIdx + (delta < 0 ? -1 : 1)).clamp(0, siblings.length - 1);
    final lo = math.min(anchorIdx, nextIdx);
    final hi = math.max(anchorIdx, nextIdx);
    final rangeIds = siblings.sublist(lo, hi + 1).toSet();
    final nextFocusId = siblings[nextIdx];

    if (selectedNodeId == nextFocusId &&
        _selectedNodeIds.length == rangeIds.length &&
        _selectedNodeIds.containsAll(rangeIds)) {
      return false;
    }

    selectedNodeId = nextFocusId;
    _selectedNodeIds
      ..clear()
      ..addAll(rangeIds);
    notifyListeners();
    return true;
  }

  /// 过滤出当前多选集合里的“顶层”节点（如果某个节点的祖先也已被选中，则忽略该子孙避免重复移动/复制）。
  List<String> topLevelSelectedNodeIds({bool excludeRoot = false}) {
    final project = _activeProject;
    if (project == null) return const <String>[];
    final raw = <String>{
      ..._selectedNodeIds,
      ?selectedNodeId,
    }.where((id) {
      final n = project.nodes[id];
      if (n == null) return false;
      if (excludeRoot && n.isRoot) return false;
      return true;
    }).toSet();

    final result = <String>[];
    for (final id in raw) {
      var cursor = project.nodes[id]?.parentId;
      var hasSelectedAncestor = false;
      var guard = 0;
      while (cursor != null && guard++ < 64) {
        if (raw.contains(cursor)) {
          hasSelectedAncestor = true;
          break;
        }
        cursor = project.nodes[cursor]?.parentId;
      }
      if (!hasSelectedAncestor) {
        result.add(id);
      }
    }
    return result;
  }

  /// 全选当前所有可见节点（忽略被折叠隐藏的子孙；专注分支模式下仅限当前钻取子树）。
  void selectAllVisibleNodes() {
    final project = _activeProject;
    if (project == null) return;
    final rootId =
        (drillDownRootId != null && project.nodes.containsKey(drillDownRootId))
            ? drillDownRootId!
            : project.rootNodeId;
    final visible = <String>{};
    void walk(String id) {
      if (!visible.add(id)) return;
      final node = project.nodes[id];
      if (node == null || node.isCollapsed) return;
      for (final cid in node.childrenIds) {
        if (project.nodes.containsKey(cid)) walk(cid);
      }
    }

    walk(rootId);
    setSelectedNodes(
      visible,
      primaryId: (selectedNodeId != null && visible.contains(selectedNodeId))
          ? selectedNodeId
          : rootId,
    );
  }

  void startEditing(String nodeId, {String? replaceInitialText}) {
    if (_activeProject?.nodes.containsKey(nodeId) != true) return;
    _setSingleSelectionInternal(nodeId);
    editingNodeId = nodeId;
    editingReplaceInitialText = replaceInitialText;
    notifyListeners();
  }

  void stopEditing() {
    if (editingNodeId == null && editingReplaceInitialText == null) return;
    editingNodeId = null;
    editingReplaceInitialText = null;
    notifyListeners();
  }

  void toggleFocusBranchMode() {
    isFocusBranchMode = !isFocusBranchMode;
    notifyListeners();
  }

  MindMapProject _mergeSheetHistorySnapshot(
    MindMapProject current,
    MindMapProject target,
  ) {
    if (target.activeSheetId != current.activeSheetId) return target;
    final currentSheets = current.resolvedSheets;
    final targetSheets = target.resolvedSheets;
    if (currentSheets.length <= 1 && targetSheets.length <= 1) return target;
    final currentIdx =
        currentSheets.indexWhere((s) => s.id == current.activeSheetId);
    final targetIdx =
        targetSheets.indexWhere((s) => s.id == target.activeSheetId);
    if (currentIdx < 0 || targetIdx < 0) return target;
    final currentSheet = currentSheets[currentIdx];
    final targetSheet = targetSheets[targetIdx];
    final activeChanged = currentSheet.title != targetSheet.title ||
        current.rootNodeId != target.rootNodeId ||
        current.layoutMode != target.layoutMode ||
        current.canvasStyle != target.canvasStyle ||
        current.nodes != target.nodes ||
        current.relationships != target.relationships ||
        current.boundaries != target.boundaries ||
        current.summaries != target.summaries ||
        current.inkStrokes != target.inkStrokes;
    if (!activeChanged) return target;
    final mergedSheets = List<MindCanvasSheet>.from(currentSheets);
    mergedSheets[currentIdx] = targetSheet;
    return current.copyWith(
      rootNodeId: target.rootNodeId,
      layoutMode: target.layoutMode,
      canvasStyle: target.canvasStyle,
      nodes: target.nodes,
      relationships: target.relationships,
      boundaries: target.boundaries,
      summaries: target.summaries,
      inkStrokes: target.inkStrokes,
      sheets: mergedSheets,
      updatedAt: target.updatedAt,
    );
  }

  void _applyHistorySnapshot(
    MindMapProject current,
    MindMapProject rawTarget,
    List<MindMapProject> oppositeStack,
  ) {
    if (rawTarget.activeSheetId != current.activeSheetId) {
      _swapSheetUndoStacks(current.activeSheetId, rawTarget.activeSheetId);
    }
    oppositeStack.add(current);
    final merged = _mergeSheetHistorySnapshot(current, rawTarget);
    _activeProject = merged;
    _pendingAiReview = null;
    editingNodeId = null;
    editingReplaceInitialText = null;
    if (_drillDownRootId != null &&
        !merged.nodes.containsKey(_drillDownRootId)) {
      _drillDownRootId = null;
    }
    if (selectedNodeId != null && !merged.nodes.containsKey(selectedNodeId)) {
      _setSingleSelectionInternal(merged.rootNodeId);
    } else {
      _selectedNodeIds.removeWhere((id) => !merged.nodes.containsKey(id));
    }
    _updateIndexSummaryFor(merged);
    _scheduleSave();
    _bumpRevisionAndPublish('project_updated');
    notifyListeners();
  }

  void undo() {
    if (_undoStack.isEmpty || _activeProject == null) return;
    _applyHistorySnapshot(
      _activeProject!,
      _undoStack.removeLast(),
      _redoStack,
    );
  }

  void redo() {
    if (_redoStack.isEmpty || _activeProject == null) return;
    _applyHistorySnapshot(
      _activeProject!,
      _redoStack.removeLast(),
      _undoStack,
    );
  }

  /// 递归汇总某个节点下所有子孙任务的完成进度（与排版引擎共用同一套算法）。
  TaskProgress computeTaskProgress(String nodeId) {
    return _activeProject?.computeTaskProgress(nodeId) ?? TaskProgress.empty;
  }

  bool _sameStringList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 统计折叠节点背后隐藏的子孙数量（用于 `+N` 徽标）。
  int countDescendants(String nodeId) {
    final project = _activeProject;
    if (project == null) return 0;
    final root = project.nodes[nodeId];
    if (root == null) return 0;
    var count = 0;
    final stack = List<String>.from(root.childrenIds);
    final visited = <String>{nodeId};
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!visited.add(id)) continue;
      final node = project.nodes[id];
      if (node == null) continue;
      count += 1;
      stack.addAll(node.childrenIds);
    }
    return count;
  }

  /// 计算“分支专注模式”下应保持高亮的节点集合（祖先链路 + 自身 + 子孙分支）。
  Set<String> computeFocusedNodeIds() {
    final project = _activeProject;
    final selId = selectedNodeId;
    if (project == null || !isFocusBranchMode || selId == null) {
      return const <String>{};
    }
    if (!project.nodes.containsKey(selId)) return const <String>{};

    final focused = <String>{selId};
    var current = project.nodes[selId];
    while (current != null && current.parentId != null) {
      focused.add(current.parentId!);
      current = project.nodes[current.parentId!];
    }

    final stack = List<String>.from(project.nodes[selId]!.childrenIds);
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!focused.add(id)) continue;
      final child = project.nodes[id];
      if (child != null) stack.addAll(child.childrenIds);
    }
    return focused;
  }

  /// 收集从根节点到选中节点的路径（用于高亮连线）。
  Set<String> computeSelectedPathIds() {
    final project = _activeProject;
    final selId = selectedNodeId;
    if (project == null || selId == null) return const <String>{};
    final path = <String>{};
    var current = project.nodes[selId];
    while (current != null) {
      if (!path.add(current.id)) break;
      current =
          current.parentId == null ? null : project.nodes[current.parentId!];
    }
    return path;
  }

  /// 搜索标题与备注均匹配关键词的节点。
  List<MindNode> searchNodes(String query) {
    final project = _activeProject;
    if (project == null) return const <MindNode>[];
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return project.nodes.values.toList();
    }
    return project.nodes.values
        .where(
          (node) =>
              node.title.toLowerCase().contains(q) ||
              node.note.toLowerCase().contains(q),
        )
        .toList();
  }

  /// 搜索跳转前自动展开目标节点的所有折叠祖先。
  void expandAncestorsOf(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    var current = project.nodes[nodeId];
    if (current == null) return;

    Map<String, MindNode>? updatedNodes;
    while (current != null && current.parentId != null) {
      final parent = project.nodes[current.parentId!];
      if (parent == null) break;
      if (parent.isCollapsed) {
        updatedNodes ??= Map<String, MindNode>.from(project.nodes);
        updatedNodes[parent.id] = parent.copyWith(isCollapsed: false);
      }
      current = parent;
    }

    if (updatedNodes != null) {
      _activeProject = project.copyWith(
        nodes: updatedNodes,
        updatedAt: DateTime.now().toUtc(),
      );
      _scheduleSave();
      notifyListeners();
    }
  }

  int _bumpProjectRevision(String projectId) {
    final next = (_projectRevisions[projectId] ?? 1) + 1;
    _projectRevisions[projectId] = next;
    return next;
  }

  void _bumpRevisionAndPublish(
    String eventType, {
    String? projectId,
    String? sheetId,
    String? nodeId,
  }) {
    _bridgeRevision++;
    final effectiveProjectId = projectId ?? _activeProject?.id;
    int? projectRev;
    if (effectiveProjectId != null && effectiveProjectId.isNotEmpty) {
      projectRev = _bumpProjectRevision(effectiveProjectId);
    }
    try {
      _harnessBridge.publishEvent(<String, dynamic>{
        'type': eventType,
        'bootId': _bridgeBootId,
        'projectId': effectiveProjectId,
        'sheetId': sheetId ?? _activeProject?.activeSheetId,
        'nodeId': nodeId ?? selectedNodeId,
        'revision': _bridgeRevision,
        'projectRevision': ?projectRev,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // 忽略单路 SSE 客户端异常，确保已提交的状态变更与 MCP 写入不被广播错误打断。
    }
  }

  // 节点删除和 AI 审核回滚共用此入口，墨迹随节点在同一步撤销。
  MindMapProject _pruneInkStrokesForRemovedNodes(
    MindMapProject previous,
    MindMapProject next,
  ) {
    if (previous.activeSheetId != next.activeSheetId ||
        next.inkStrokes.isEmpty) {
      return next;
    }
    bool removed(MindInkStroke stroke) =>
        stroke.scope != InkStrokeScope.canvas &&
        previous.nodes.containsKey(stroke.anchorNodeId) &&
        !next.nodes.containsKey(stroke.anchorNodeId);

    if (!next.inkStrokes.any(removed)) return next;
    return next.copyWith(
      inkStrokes: next.inkStrokes.where((s) => !removed(s)).toList(),
    );
  }

  void _commitMutation(
    MindMapProject nextProject, {
    String eventType = 'project_updated',
    bool restoringSnapshot = false,
    String? changedSheetId,
    String? changedNodeId,
  }) {
    final previous = _activeProject;
    if (previous != null) {
      if (!restoringSnapshot) {
        nextProject = _pruneInkStrokesForRemovedNodes(previous, nextProject);
      }
      _pushUndo(previous);
    }
    _redoStack.clear();
    _activeProject = nextProject;
    _updateIndexSummaryFor(nextProject);
    _scheduleSave();
    _bumpRevisionAndPublish(
      eventType,
      projectId: nextProject.id,
      sheetId: changedSheetId ?? nextProject.activeSheetId,
      nodeId: changedNodeId,
    );
    notifyListeners();
  }

  void _pushUndo(MindMapProject snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > _maxHistoryLength) {
      _undoStack.removeAt(0);
    }
  }

  void _updateIndexSummaryFor(MindMapProject project) {
    if (isViewingSharedProject) return;
    _projectPreviewCache.put(project.id, (
      updatedAt: project.updatedAt,
      project: project,
    ));
    final updatedList = _index.projects.map((summary) {
      if (summary.id != project.id) return summary;
      return summary.copyWith(
        name: project.name,
        updatedAt: project.updatedAt,
        nodeCount: project.nodes.length,
      );
    }).toList();
    _index = _index.copyWith(
      lastActiveProjectId: project.id,
      projects: updatedList,
    );
  }

  void _scheduleSave({bool scheduleAutoSync = true}) {
    if (isViewingSharedProject) return;
    if (!scheduleAutoSync && !_hasDirtyChanges) {
      _pendingSaveSkipAutoSync = true;
    } else if (scheduleAutoSync) {
      _pendingSaveSkipAutoSync = false;
    }
    _hasDirtyChanges = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDebounceDuration, () {
      final shouldAutoSync = !_pendingSaveSkipAutoSync;
      _pendingSaveSkipAutoSync = false;
      unawaited(flushSave(scheduleAutoSync: shouldAutoSync));
    });
  }

  /// 立即串行把内存中的最新修改写入本地存储；写盘期间若又有新改动会自动再补写一轮。
  Future<void> flushSave({bool scheduleAutoSync = true}) async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_appearanceSaveTimer?.isActive ?? false) {
      _appearanceSaveTimer!.cancel();
      _appearanceSaveTimer = null;
      await _saveAppearancePrefs();
    }
    if (isViewingSharedProject) return;

    while (_inFlightSave != null) {
      await _inFlightSave;
    }
    if (!_hasDirtyChanges || _activeProject == null || isViewingSharedProject) {
      return;
    }

    final future = _runFlushLoop(scheduleAutoSync: scheduleAutoSync);
    _inFlightSave = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightSave, future)) {
        _inFlightSave = null;
      }
    }
  }

  Future<void> _runFlushLoop({bool scheduleAutoSync = true}) async {
    final prevSaveError = lastSaveError;
    _setSaving(true);
    try {
      while (_hasDirtyChanges &&
          _activeProject != null &&
          !isViewingSharedProject) {
        final projectToSave = _activeProject!;
        final effectiveAutoSync = scheduleAutoSync && !_pendingSaveSkipAutoSync;
        _hasDirtyChanges = false;
        _pendingSaveSkipAutoSync = false;
        try {
          await _storage.saveProject(projectToSave);
          await _saveIndexSerialized();
          final now = DateTime.now().toUtc();
          final previous = _lastAutomaticSnapshot[projectToSave.id];
          if (previous == null ||
              now.difference(previous) >= const Duration(minutes: 10)) {
            _lastAutomaticSnapshot[projectToSave.id] = now;
            unawaited(_snapshotQuietly(projectToSave));
          }
          lastSaveError = null;
          lastSavedAt = DateTime.now();
          if (effectiveAutoSync) {
            _scheduleAutoGitHubSync();
          }
        } catch (error) {
          _hasDirtyChanges = true;
          lastSaveError = error.toString();
          break;
        }
      }
    } finally {
      _setSaving(false);
      if (lastSaveError != prevSaveError) {
        _safeNotify();
      }
    }
  }

  void _bumpAiStreamingDraftsRevision() {
    if (!_disposed) {
      _aiStreamingDraftsRevision.value = _aiStreamingDraftsRevision.value + 1;
    }
  }

  void _setSaving(bool value) {
    if (_disposed || _isSavingNotifier.value == value) return;
    _isSavingNotifier.value = value;
  }

  void _setSyncingGitHub(bool value) {
    if (_disposed || _isSyncingGitHubNotifier.value == value) return;
    _isSyncingGitHubNotifier.value = value;
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    if (_appearanceSaveTimer?.isActive ?? false) {
      _appearanceSaveTimer!.cancel();
      _appearanceSaveTimer = null;
      unawaited(_saveAppearancePrefs());
    } else {
      _appearanceSaveTimer?.cancel();
      _appearanceSaveTimer = null;
    }
    _autoSyncTimer?.cancel();
    for (final token in _aiCancelTokens.values) {
      token.cancel();
    }
    _aiCancelTokens.clear();
    _aiStreamingDrafts.clear();
    _aiContextPreviewCache.clear();
    _lastHashedProject = null;
    _lastHashedProjectValue = null;
    GlobalSearchService.clearCache(this);
    _aiService.close();
    _githubSyncService.close();
    unawaited(_harnessBridge.stop());
    appearanceRevision.dispose();
    uiScaleListenable.dispose();
    _aiCanvasEffect.dispose();
    _aiThinkingNodeIds.dispose();
    _aiStreamingDraftsRevision.dispose();
    _isSavingNotifier.dispose();
    _isSyncingGitHubNotifier.dispose();
    super.dispose();
  }
}
