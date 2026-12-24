import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../canvas/markdown_node_content.dart';
import '../models/ai_config.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/node_chat.dart';
import '../models/project_index.dart';
import '../services/ai_service.dart';
import '../services/harness_bridge_service.dart';
import '../storage/storage_repository.dart';
import '../theme/node_palette.dart';

/// 自动排版模式下，拖放目标卡片的落点区域。
enum DropZone {
  above,
  inside,
  below,
}

/// 导图大管家：负责所有节点规则、任务进度汇总、撤销重做与自动防抖存盘。
class MindMapController extends ChangeNotifier {
  MindMapController({
    required this._storage,
    AiService? aiService,
    AiConfig? initialAiConfig,
    HarnessBridgeService? harnessBridge,
    this.persistAppearance = true,
    this.enableLocalBridge = false,
  })  : _aiService = aiService ?? HttpAiService(),
        _aiConfig = initialAiConfig ?? const AiConfig(),
        _harnessBridge = harnessBridge ?? createHarnessBridgeService();

  static const int _maxHistoryLength = 100;
  static const Duration _saveDebounceDuration = Duration(milliseconds: 500);
  static const Uuid _uuid = Uuid();
  static const String _prefThemeMode = 'exmind.appearance.themeMode';
  static const String _prefSurfaceLighting = 'exmind.appearance.surfaceLighting';
  static const String _prefSurfaceFinish = 'exmind.appearance.surfaceFinish';
  static const String _prefTactileMotion = 'exmind.appearance.tactileMotion';
  static const String _prefDensity = 'exmind.appearance.density';
  static const String _prefAccentSeed = 'exmind.appearance.accentSeed';
  static const String _prefUiScale = 'exmind.appearance.uiScale';
  static const String _prefAiBaseUrl = 'exmind.ai.baseUrl';
  static const String _prefAiApiKey = 'exmind.ai.apiKey';
  static const String _prefAiModel = 'exmind.ai.model';
  static const String _prefAiTemperature = 'exmind.ai.temperature';
  static const String _prefMcpEnabled = 'exmind.mcp.enabled';
  static const String _prefMcpPort = 'exmind.mcp.port';
  static const Color _defaultAccentSeed = Color(0xFF3B6EF5);

  final ProjectStorageRepository _storage;
  final AiService _aiService;
  final HarnessBridgeService _harnessBridge;
  final bool persistAppearance;
  final bool enableLocalBridge;

  ProjectIndex _index = ProjectIndex();
  MindMapProject? _activeProject;

  String? selectedNodeId;
  String? _selectionAnchorId;
  final Set<String> _selectedNodeIds = <String>{};
  String? editingNodeId;
  bool isFocusBranchMode = false;
  ThemeMode themeMode = ThemeMode.light;
  bool _surfaceLightingEnabled = true;
  AetherFinish _surfaceFinish = AetherFinish.dynamic;
  bool _tactileMotionEnabled = true;
  AetherDensity _density = AetherDensity.standard;
  Color _accentSeed = _defaultAccentSeed;
  double _uiScale = 1.0;
  AiConfig _aiConfig;
  bool _isAiGeneratingMap = false;
  final Set<String> _aiDecomposingNodeIds = <String>{};
  final Set<String> _aiChatSendingNodeIds = <String>{};
  final Map<String, List<ChatMessage>> _nodeChats =
      <String, List<ChatMessage>>{};
  final Set<String> _loadedChatNodeIds = <String>{};
  bool _mcpEnabled = true;
  int _mcpPort = HarnessBridgeService.defaultPort;

  bool get surfaceLightingEnabled => _surfaceLightingEnabled;
  AetherFinish get surfaceFinish => _surfaceFinish;
  bool get tactileMotionEnabled => _tactileMotionEnabled;
  AetherDensity get density => _density;
  Color get accentSeed => _accentSeed;
  double get uiScale => _uiScale;
  AiConfig get aiConfig => _aiConfig;
  bool get isAiConfigured => _aiConfig.isConfigured;
  bool get isAiGeneratingMap => _isAiGeneratingMap;
  bool get supportsLocalMcpServer => _harnessBridge.supportsLocalServer;
  bool get supportsHarnessJumpBack =>
      enableLocalBridge && _harnessBridge.supportsJumpBack;
  bool get mcpServerEnabled => _mcpEnabled;
  int get mcpConfiguredPort => _mcpPort;
  int get mcpActivePort => _harnessBridge.activePort;
  HarnessServerState get mcpServerState => _harnessBridge.state;
  String? get mcpServerError => _harnessBridge.lastError;
  String get mcpEndpointUrl => _harnessBridge.mcpEndpointUrl;
  String get hookBaseUrl => _harnessBridge.hookBaseUrl;
  bool isAiDecomposingNode(String nodeId) =>
      _aiDecomposingNodeIds.contains(nodeId);
  bool isNodeChatSending(String nodeId) =>
      _aiChatSendingNodeIds.contains(nodeId);
  List<ChatMessage> nodeChatMessages(String nodeId) =>
      List<ChatMessage>.unmodifiable(_nodeChats[nodeId] ?? const <ChatMessage>[]);

  bool isLoading = true;
  bool isSaving = false;
  bool _hasDirtyChanges = false;
  bool _disposed = false;
  Future<void>? _inFlightSave;
  String? lastSaveError;
  DateTime? lastSavedAt;
  String storageDescription = '';

  final List<MindMapProject> _undoStack = <MindMapProject>[];
  final List<MindMapProject> _redoStack = <MindMapProject>[];
  final List<String> recentColors = <String>[];

  /// 仅供根部主题与光影监听，避免选中节点/拖拽画布时触发 MaterialApp 整棵重建。
  final ValueNotifier<int> appearanceRevision = ValueNotifier<int>(0);

  /// 仅供整体界面缩放监听，拖动缩放滑块时只做轻量矩阵变换，零主题重建。
  final ValueNotifier<double> uiScaleListenable = ValueNotifier<double>(1.0);

  Timer? _appearanceSaveTimer;

  MindMapProject? _freeDragStartSnapshot;
  String? _freeDragNodeId;
  Map<String, Offset> _freeDragOrigins = const <String, Offset>{};
  Offset _freeDragAccumulatedDelta = Offset.zero;
  bool _freeDragActivated = false;
  Timer? _saveTimer;

  List<_CopiedNodeTree> _copiedSubtrees = const <_CopiedNodeTree>[];
  String? _lastCopiedPlainText;

  bool get hasInternalClipboard => _copiedSubtrees.isNotEmpty;
  String? get lastCopiedPlainText => _lastCopiedPlainText;

  static const double _freeDragActivationThreshold = 3.0;

  ProjectIndex get index => _index;
  List<ProjectSummary> get projects => _index.projects;
  MindMapProject? get activeProject => _activeProject;
  bool get isEditing => editingNodeId != null;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  LayoutMode get layoutMode => _activeProject?.layoutMode ?? LayoutMode.auto;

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

  Future<void> initialize() async {
    isLoading = true;
    notifyListeners();

    try {
      await _loadAppearancePrefs();
      storageDescription = await _storage.getStorageDescription();
      final loadedIndex = await _storage.loadIndex();
      _index = loadedIndex;

      if (_index.projects.isEmpty) {
        final starter = MindMapProject.createStarter();
        await _persistNewProject(starter, switchToIt: true);
      } else {
        final targetId = _index.lastActiveProjectId ?? _index.projects.first.id;
        final loadedProject = await _storage.loadProject(targetId) ??
            await _storage.loadProject(_index.projects.first.id);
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
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _persistNewProject(
    MindMapProject project, {
    required bool switchToIt,
  }) async {
    await _storage.saveProject(project);
    final summary = ProjectSummary(
      id: project.id,
      name: project.name,
      updatedAt: project.updatedAt,
      nodeCount: project.nodes.length,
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
    await _storage.saveIndex(_index);
    if (switchToIt) {
      _activeProject = project;
      _setSingleSelectionInternal(project.rootNodeId);
      editingNodeId = null;
      _undoStack.clear();
      _redoStack.clear();
    }
    lastSavedAt = DateTime.now();
  }

  Future<void> switchProject(String projectId) async {
    if (_activeProject?.id == projectId) return;
    await flushSave();
    final loaded = await _storage.loadProject(projectId);
    if (loaded == null) return;
    _activeProject = loaded;
    _setSingleSelectionInternal(loaded.rootNodeId);
    editingNodeId = null;
    _undoStack.clear();
    _redoStack.clear();
    _index = _index.copyWith(lastActiveProjectId: projectId);
    await _storage.saveIndex(_index);
    notifyListeners();
  }

  Future<void> createProject(String rawName) async {
    final name = rawName.trim().isEmpty ? '未命名项目' : rawName.trim();
    await flushSave();
    final project = MindMapProject.createEmpty(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: name,
    );
    await _persistNewProject(project, switchToIt: true);
    notifyListeners();
  }

  Future<void> renameProject(String projectId, String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty || _activeProject?.id != projectId) return;

    final project = _activeProject!;
    final root = project.nodes[project.rootNodeId];
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    if (root != null) {
      updatedNodes[root.id] = root.copyWith(
        title: name,
        updatedAt: DateTime.now().toUtc(),
      );
    }
    _commitMutation(
      project.copyWith(
        name: name,
        nodes: updatedNodes,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    await flushSave();
  }

  Future<void> deleteProject(String projectId) async {
    await flushSave();
    await _storage.deleteProject(projectId);
    final remaining =
        _index.projects.where((p) => p.id != projectId).toList();
    if (remaining.isEmpty) {
      _index = _index.copyWith(projects: remaining);
      final fresh = MindMapProject.createEmpty(
        id: 'proj_${_uuid.v4().substring(0, 8)}',
        name: '我的第一个项目',
      );
      await _persistNewProject(fresh, switchToIt: true);
      notifyListeners();
      return;
    }

    final nextId = _activeProject?.id == projectId
        ? remaining.first.id
        : (_activeProject?.id ?? remaining.first.id);
    _index = _index.copyWith(
      lastActiveProjectId: nextId,
      projects: remaining,
    );
    await _storage.saveIndex(_index);

    if (_activeProject?.id == projectId) {
      final loaded = await _storage.loadProject(nextId);
      _activeProject = loaded;
      _setSingleSelectionInternal(loaded?.rootNodeId);
      editingNodeId = null;
      _undoStack.clear();
      _redoStack.clear();
    }
    notifyListeners();
  }

  void selectNode(String? nodeId) {
    final nextSet = nodeId == null ? const <String>{} : <String>{nodeId};
    if (selectedNodeId == nodeId &&
        _selectedNodeIds.length == nextSet.length &&
        _selectedNodeIds.containsAll(nextSet)) {
      return;
    }
    _setSingleSelectionInternal(nodeId);
    notifyListeners();
  }

  /// 清空当前所有节点选中状态（点击空白画布或按 Esc 时调用）。
  void clearSelection() {
    final hadEditing = editingNodeId != null;
    final hadSelection = selectedNodeId != null || _selectedNodeIds.isNotEmpty;
    if (!hadEditing && !hadSelection) return;
    editingNodeId = null;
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
      final siblings = project.nodes[anchor.parentId!]?.childrenIds ?? const <String>[];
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

      walk(project.rootNodeId);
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

  void startEditing(String nodeId) {
    if (_activeProject?.nodes.containsKey(nodeId) != true) return;
    _setSingleSelectionInternal(nodeId);
    editingNodeId = nodeId;
    notifyListeners();
  }

  void stopEditing() {
    if (editingNodeId == null) return;
    editingNodeId = null;
    notifyListeners();
  }

  void toggleFocusBranchMode() {
    isFocusBranchMode = !isFocusBranchMode;
    notifyListeners();
  }

  Future<void> _loadAppearancePrefs() async {
    if (!persistAppearance) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final themeIdx = prefs.getInt(_prefThemeMode);
      if (themeIdx != null && themeIdx >= 0 && themeIdx < ThemeMode.values.length) {
        themeMode = ThemeMode.values[themeIdx];
      }
      _surfaceLightingEnabled = prefs.getBool(_prefSurfaceLighting) ?? true;
      final finishIdx = prefs.getInt(_prefSurfaceFinish);
      if (finishIdx != null &&
          finishIdx >= 0 &&
          finishIdx < AetherFinish.values.length) {
        _surfaceFinish = AetherFinish.values[finishIdx];
      }
      _tactileMotionEnabled = prefs.getBool(_prefTactileMotion) ?? true;
      final densityIdx = prefs.getInt(_prefDensity);
      if (densityIdx != null &&
          densityIdx >= 0 &&
          densityIdx < AetherDensity.values.length) {
        _density = AetherDensity.values[densityIdx];
      }
      final seedVal = prefs.getInt(_prefAccentSeed);
      if (seedVal != null) {
        _accentSeed = Color(seedVal);
      }
      final savedScale = prefs.getDouble(_prefUiScale);
      if (savedScale != null && savedScale.isFinite) {
        _uiScale = savedScale.clamp(0.75, 1.50);
        uiScaleListenable.value = _uiScale;
      }
      final savedBaseUrl = prefs.getString(_prefAiBaseUrl);
      final savedApiKey = prefs.getString(_prefAiApiKey);
      final savedModel = prefs.getString(_prefAiModel);
      final savedTemp = prefs.getDouble(_prefAiTemperature);
      if (savedBaseUrl != null ||
          savedApiKey != null ||
          savedModel != null ||
          savedTemp != null) {
        _aiConfig = _aiConfig.copyWith(
          baseUrl: savedBaseUrl ?? _aiConfig.baseUrl,
          apiKey: savedApiKey ?? _aiConfig.apiKey,
          model: savedModel ?? _aiConfig.model,
          temperature:
              savedTemp != null && savedTemp.isFinite
                  ? savedTemp.clamp(0.0, 1.5)
                  : _aiConfig.temperature,
        );
      }
      _mcpEnabled = prefs.getBool(_prefMcpEnabled) ?? true;
      final savedMcpPort = prefs.getInt(_prefMcpPort);
      if (savedMcpPort != null &&
          savedMcpPort >= 1024 &&
          savedMcpPort <= 65535) {
        _mcpPort = savedMcpPort;
      }
      _bumpAppearanceRevision();
    } catch (_) {
      // 忽略偏好读取异常，回退默认外观设置。
    }
  }

  void _bumpAppearanceRevision() {
    if (!_disposed) {
      appearanceRevision.value++;
    }
  }

  void _scheduleAppearanceSave() {
    if (!persistAppearance) return;
    _appearanceSaveTimer?.cancel();
    _appearanceSaveTimer = Timer(const Duration(milliseconds: 260), () {
      unawaited(_saveAppearancePrefs());
    });
  }

  Future<void> _saveAppearancePrefs() async {
    if (!persistAppearance) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefThemeMode, themeMode.index);
      await prefs.setBool(_prefSurfaceLighting, _surfaceLightingEnabled);
      await prefs.setInt(_prefSurfaceFinish, _surfaceFinish.index);
      await prefs.setBool(_prefTactileMotion, _tactileMotionEnabled);
      await prefs.setInt(_prefDensity, _density.index);
      await prefs.setInt(_prefAccentSeed, _accentSeed.toARGB32());
      await prefs.setDouble(_prefUiScale, _uiScale);
      await prefs.setString(_prefAiBaseUrl, _aiConfig.baseUrl);
      await prefs.setString(_prefAiApiKey, _aiConfig.apiKey);
      await prefs.setString(_prefAiModel, _aiConfig.model);
      await prefs.setDouble(_prefAiTemperature, _aiConfig.temperature);
      await prefs.setBool(_prefMcpEnabled, _mcpEnabled);
      await prefs.setInt(_prefMcpPort, _mcpPort);
    } catch (_) {
      // 忽略偏好写入异常，不影响导图主流程。
    }
  }

  // ── 本地 MCP / Hook 服务与外部 AI Harness 实时联动 ──

  HarnessBridgeCallbacks _buildBridgeCallbacks() {
    return HarnessBridgeCallbacks(
      listProjects: listProjectsPayload,
      getNodeContext: getNodeContextPayload,
      bindSession: _handleBridgeBindSession,
      unbindSession: _handleBridgeUnbindSession,
      updateTodos: _handleBridgeUpdateTodos,
      reportResult: _handleBridgeReportResult,
      addChildNodes: _handleBridgeAddChildNodes,
    );
  }

  /// 启动（或按新端口重启）桌面端本地 MCP + Hook 服务。
  Future<void> startLocalMcpServer({int? port}) async {
    if (port != null) {
      _mcpPort = port == 0 ? 0 : port.clamp(1024, 65535);
      _scheduleAppearanceSave();
    }
    if (!_harnessBridge.supportsLocalServer) {
      _safeNotify();
      return;
    }
    await _harnessBridge.start(
      port: _mcpPort,
      callbacks: _buildBridgeCallbacks(),
    );
    _safeNotify();
  }

  /// 停止本地 MCP + Hook 服务。
  Future<void> stopLocalMcpServer() async {
    await _harnessBridge.stop();
    _safeNotify();
  }

  /// 开关本地 MCP 服务并持久化偏好。
  Future<void> setMcpServerEnabled(bool enabled) async {
    if (_mcpEnabled == enabled) return;
    _mcpEnabled = enabled;
    _scheduleAppearanceSave();
    if (enabled) {
      await startLocalMcpServer();
    } else {
      await stopLocalMcpServer();
    }
  }

  /// 更新本地 MCP 服务端口并立即重启监听（当服务开启时）。
  Future<void> setMcpPort(int port) async {
    final safe = port.clamp(1024, 65535);
    if (_mcpPort == safe && _harnessBridge.state == HarnessServerState.running) {
      return;
    }
    _mcpPort = safe;
    _scheduleAppearanceSave();
    if (_mcpEnabled && _harnessBridge.supportsLocalServer) {
      await startLocalMcpServer(port: safe);
    } else {
      _safeNotify();
    }
  }

  /// 供 MCP `list_projects` 与 `/api/projects` 返回紧凑项目与节点大纲。
  Map<String, dynamic> listProjectsPayload() {
    final active = _activeProject;
    final outline = <Map<String, dynamic>>[];
    if (active != null) {
      void walk(String nodeId, int depth, Set<String> visited) {
        if (!visited.add(nodeId)) return;
        final node = active.nodes[nodeId];
        if (node == null) return;
        outline.add(<String, dynamic>{
          'id': node.id,
          'parentId': node.parentId,
          'depth': depth,
          'title': extractPlainFirstLine(node.title),
          'isTask': node.isTask,
          'isDone': node.isDone,
          if (node.harness != null)
            'harness': <String, dynamic>{
              'harnessName': node.harness!.harnessName,
              'sessionId': node.harness!.sessionId,
              if (node.harness!.sessionTitle != null)
                'sessionTitle': node.harness!.sessionTitle,
              'status': node.harness!.status,
              'doneTodos': node.harness!.doneTodoCount,
              'totalTodos': node.harness!.totalTodoCount,
            },
        });
        for (final cid in node.childrenIds) {
          walk(cid, depth + 1, visited);
        }
      }

      walk(active.rootNodeId, 0, <String>{});
    }

    return <String, dynamic>{
      'ok': true,
      'activeProjectId': active?.id,
      'activeProjectName': active?.name,
      'selectedNodeId': selectedNodeId,
      'projects': _index.projects.map((p) => p.toJson()).toList(),
      'activeOutline': outline,
    };
  }

  /// 供 MCP `get_node_context` 与 `/api/node/context` 读取节点上下文。
  Map<String, dynamic> getNodeContextPayload(String? nodeId) {
    final project = _activeProject;
    if (project == null) {
      return <String, dynamic>{'ok': false, 'error': '当前没有打开的导图项目'};
    }
    final targetId = (nodeId ?? '').trim().isEmpty
        ? (selectedNodeId ?? project.rootNodeId)
        : nodeId!.trim();
    final node = project.nodes[targetId];
    if (node == null) {
      return <String, dynamic>{
        'ok': false,
        'error': '未找到节点：$targetId',
      };
    }

    final children = node.childrenIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .map(
          (c) => <String, dynamic>{
            'id': c.id,
            'title': extractPlainFirstLine(c.title),
            'isTask': c.isTask,
            'isDone': c.isDone,
          },
        )
        .toList();

    return <String, dynamic>{
      'ok': true,
      'projectId': project.id,
      'projectName': project.name,
      'nodeId': node.id,
      'title': node.title,
      'isTask': node.isTask,
      'isDone': node.isDone,
      'dueDate': node.dueDate,
      'note': node.note,
      'attachments': node.attachments.map((a) => a.toJson()).toList(),
      'children': children,
      'harness': node.harness?.toJson(),
      'contextSummary': buildNodeContextSummary(node.id),
    };
  }

  String? _resolveHarnessTargetNodeId(String? requestedNodeId) {
    final project = _activeProject;
    if (project == null) return null;
    final trimmed = (requestedNodeId ?? '').trim();
    if (trimmed.isNotEmpty) {
      return project.nodes.containsKey(trimmed) ? trimmed : null;
    }
    if (selectedNodeId != null && project.nodes.containsKey(selectedNodeId)) {
      return selectedNodeId;
    }
    return project.rootNodeId;
  }

  static List<HarnessTodoItem> _parseTodoItems(Object? raw) {
    if (raw is! List) return const <HarnessTodoItem>[];
    final items = <HarnessTodoItem>[];
    var idx = 1;
    for (final entry in raw) {
      if (entry is Map<String, dynamic>) {
        final title = (entry['title'] ?? entry['text'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final status = entry['status']?.toString().trim();
        final isDone = entry['isDone'] == true || status == 'done';
        final id = (entry['id'] ?? 'todo_$idx').toString();
        items.add(
          HarnessTodoItem(
            id: id,
            title: title,
            isDone: isDone,
            status: status ?? (isDone ? 'done' : 'pending'),
          ),
        );
        idx++;
      } else if (entry is String && entry.trim().isNotEmpty) {
        items.add(
          HarnessTodoItem(
            id: 'todo_$idx',
            title: entry.trim(),
            isDone: false,
            status: 'pending',
          ),
        );
        idx++;
      }
    }
    return items;
  }

  /// 静默更新节点 Harness 状态（走自动防抖存盘，不刷爆用户的 Undo 历史栈）。
  void _applyLiveHarnessMutation(String nodeId, MindNode updatedNode) {
    final project = _activeProject;
    if (project == null) return;
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes)
      ..[nodeId] = updatedNode;
    final nextProject = project.copyWith(nodes: updatedNodes, updatedAt: now);
    _activeProject = nextProject;
    _updateIndexSummaryFor(nextProject);
    _scheduleSave();
    _safeNotify();
  }

  /// 绑定或更新某个节点的外部 AI Harness 会话。
  bool bindHarnessSession({
    String? nodeId,
    required String harnessName,
    required String sessionId,
    String? sessionTitle,
    String status = 'running',
    String? summary,
    String? workspacePath,
    String? resumeCommand,
    List<HarnessTodoItem>? todos,
    bool recordUndo = false,
  }) {
    final project = _activeProject;
    final targetId = _resolveHarnessTargetNodeId(nodeId);
    if (project == null || targetId == null) return false;
    final node = project.nodes[targetId];
    if (node == null) return false;

    final now = DateTime.now().toUtc();
    final prev = node.harness;
    final cleanTitle = sessionTitle?.trim();
    final binding = HarnessBinding(
      harnessName: harnessName.trim().isEmpty
          ? (prev?.harnessName ?? 'External Harness')
          : harnessName.trim(),
      sessionId: sessionId.trim().isEmpty
          ? (prev?.sessionId ?? 'session_${_uuid.v4().substring(0, 6)}')
          : sessionId.trim(),
      sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
          ? prev?.sessionTitle
          : cleanTitle,
      status: status.trim().isEmpty ? 'running' : status.trim(),
      summary: summary ?? prev?.summary,
      workspacePath: workspacePath ?? prev?.workspacePath,
      resumeCommand: resumeCommand ?? prev?.resumeCommand,
      todos: todos ?? prev?.todos ?? const <HarnessTodoItem>[],
      updatedAt: now,
    );
    final updatedNode = node.copyWith(harness: binding, updatedAt: now);
    if (recordUndo) {
      final updatedNodes = Map<String, MindNode>.from(project.nodes)
        ..[targetId] = updatedNode;
      _commitMutation(project.copyWith(nodes: updatedNodes, updatedAt: now));
    } else {
      _applyLiveHarnessMutation(targetId, updatedNode);
    }
    return true;
  }

  /// 刷新节点上正在执行的外部 AI 任务 TodoList。
  bool updateHarnessTodos({
    String? nodeId,
    required List<HarnessTodoItem> todos,
    String? status,
    String? summary,
    String? harnessName,
    String? sessionId,
    String? sessionTitle,
  }) {
    final project = _activeProject;
    final targetId = _resolveHarnessTargetNodeId(nodeId);
    if (project == null || targetId == null) return false;
    final node = project.nodes[targetId];
    if (node == null) return false;

    final now = DateTime.now().toUtc();
    final prev = node.harness;
    final cleanTitle = sessionTitle?.trim();
    final nextBinding = (prev ??
            HarnessBinding(
              harnessName: (harnessName ?? '').trim().isEmpty
                  ? 'External Harness'
                  : harnessName!.trim(),
              sessionId: (sessionId ?? '').trim().isEmpty
                  ? 'sess_${_uuid.v4().substring(0, 6)}'
                  : sessionId!.trim(),
              sessionTitle:
                  (cleanTitle == null || cleanTitle.isEmpty) ? null : cleanTitle,
              status: 'running',
              updatedAt: now,
            ))
        .copyWith(
      harnessName: (harnessName ?? '').trim().isEmpty ? null : harnessName!.trim(),
      sessionId: (sessionId ?? '').trim().isEmpty ? null : sessionId!.trim(),
      sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
          ? prev?.sessionTitle
          : cleanTitle,
      status: (status ?? '').trim().isEmpty ? null : status!.trim(),
      summary: summary ?? prev?.summary,
      todos: todos,
      updatedAt: now,
    );

    _applyLiveHarnessMutation(
      targetId,
      node.copyWith(harness: nextBinding, updatedAt: now),
    );
    return true;
  }

  /// 回写外部 AI 任务执行结果，可选同步勾选任务完成或将摘要追加到备注。
  bool reportHarnessResult({
    String? nodeId,
    required String status,
    String? summary,
    bool markNodeDone = false,
    bool appendToNote = false,
  }) {
    final project = _activeProject;
    final targetId = _resolveHarnessTargetNodeId(nodeId);
    if (project == null || targetId == null) return false;
    final node = project.nodes[targetId];
    if (node == null) return false;

    final now = DateTime.now().toUtc();
    final prev = node.harness;
    final cleanSummary = summary?.trim();
    final nextBinding = (prev ??
            HarnessBinding(
              harnessName: 'External Harness',
              sessionId: 'sess_${_uuid.v4().substring(0, 6)}',
              updatedAt: now,
            ))
        .copyWith(
      status: status.trim().isEmpty ? 'done' : status.trim(),
      summary: cleanSummary ?? prev?.summary,
      updatedAt: now,
    );

    var nextNote = node.note;
    if (appendToNote && cleanSummary != null && cleanSummary.isNotEmpty) {
      final stamp =
          '${now.toLocal().month.toString().padLeft(2, '0')}-${now.toLocal().day.toString().padLeft(2, '0')} '
          '${now.toLocal().hour.toString().padLeft(2, '0')}:${now.toLocal().minute.toString().padLeft(2, '0')}';
      final prefix = nextNote.trim().isEmpty ? '' : '${nextNote.trimRight()}\n\n';
      nextNote =
          '$prefix- [${nextBinding.harnessName} · $stamp] $cleanSummary';
    }

    _applyLiveHarnessMutation(
      targetId,
      node.copyWith(
        harness: nextBinding,
        isTask: markNodeDone ? true : node.isTask,
        isDone: markNodeDone ? true : node.isDone,
        note: nextNote,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 解除节点的外部 AI Harness 绑定（支持 Ctrl+Z 撤销）。
  void unbindHarness(String nodeId) {
    final project = _activeProject;
    final node = project?.nodes[nodeId];
    if (project == null || node == null || node.harness == null) return;
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes)
      ..[nodeId] = node.copyWith(harness: null, updatedAt: now);
    _commitMutation(project.copyWith(nodes: updatedNodes, updatedAt: now));
  }

  /// 桌面端点击会话标识后反向跳转回原工作目录或恢复命令行对话。
  Future<HarnessJumpResult> jumpBackToNodeHarness(String nodeId) async {
    final node = _activeProject?.nodes[nodeId];
    final binding = node?.harness;
    if (binding == null) {
      return const HarnessJumpResult(
        success: false,
        message: '该节点尚未绑定外部 AI 会话',
      );
    }
    return _harnessBridge.jumpBackToSession(binding);
  }

  /// 桌面端直接打开节点绑定的外部 AI 工作区本地目录。
  Future<HarnessJumpResult> openNodeHarnessWorkspace(String nodeId) async {
    final workspace = _activeProject?.nodes[nodeId]?.harness?.workspacePath;
    if (workspace == null || workspace.trim().isEmpty) {
      return const HarnessJumpResult(
        success: false,
        message: '该会话尚未填写本地工作目录',
      );
    }
    return _harnessBridge.openWorkspaceFolder(workspace);
  }

  Map<String, dynamic> _handleBridgeBindSession(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final ok = bindHarnessSession(
      nodeId: targetId,
      harnessName: (args['harnessName'] ?? 'External Harness').toString(),
      sessionId: (args['sessionId'] ?? '').toString(),
      sessionTitle: args['sessionTitle']?.toString(),
      status: (args['status'] ?? 'running').toString(),
      summary: args['summary']?.toString(),
      workspacePath: args['workspacePath']?.toString(),
      resumeCommand: args['resumeCommand']?.toString(),
      todos: args.containsKey('todos') ? _parseTodoItems(args['todos']) : null,
    );
    return <String, dynamic>{
      'ok': ok,
      'nodeId': targetId,
      'harness': _activeProject?.nodes[targetId]?.harness?.toJson(),
    };
  }

  Map<String, dynamic> _handleBridgeUpdateTodos(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final todos = _parseTodoItems(args['todos']);
    final ok = updateHarnessTodos(
      nodeId: targetId,
      todos: todos,
      status: args['status']?.toString(),
      summary: args['summary']?.toString(),
      harnessName: args['harnessName']?.toString(),
      sessionId: args['sessionId']?.toString(),
      sessionTitle: args['sessionTitle']?.toString(),
    );
    return <String, dynamic>{
      'ok': ok,
      'nodeId': targetId,
      'todoCount': todos.length,
      'harness': _activeProject?.nodes[targetId]?.harness?.toJson(),
    };
  }

  Map<String, dynamic> _handleBridgeReportResult(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final ok = reportHarnessResult(
      nodeId: targetId,
      status: (args['status'] ?? 'done').toString(),
      summary: args['summary']?.toString(),
      markNodeDone: args['markNodeDone'] == true,
      appendToNote: args['appendToNote'] == true,
    );
    return <String, dynamic>{
      'ok': ok,
      'nodeId': targetId,
      'harness': _activeProject?.nodes[targetId]?.harness?.toJson(),
    };
  }

  Map<String, dynamic> _handleBridgeUnbindSession(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final project = _activeProject;
    final node = project?.nodes[targetId];
    if (project == null || node == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    if (node.harness != null) {
      _applyLiveHarnessMutation(
        targetId,
        node.copyWith(harness: null, updatedAt: DateTime.now().toUtc()),
      );
    }
    return <String, dynamic>{'ok': true, 'nodeId': targetId};
  }

  Map<String, dynamic> _handleBridgeAddChildNodes(Map<String, dynamic> args) {
    final parentId = _resolveHarnessTargetNodeId(
      (args['parentNodeId'] ?? args['nodeId']) as String?,
    );
    final project = _activeProject;
    final parent = parentId == null ? null : project?.nodes[parentId];
    if (project == null || parentId == null || parent == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标父节点'};
    }
    final rawList = args['nodes'];
    if (rawList is! List || rawList.isEmpty) {
      return <String, dynamic>{'ok': false, 'error': '缺少待新增的 nodes 列表'};
    }

    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    final existingDirectTitles = parent.childrenIds
        .map((id) => updatedNodes[id]?.title.trim())
        .whereType<String>()
        .toSet();
    final createdIds = <String>[];

    String? insertNode(Object? raw, String pid, {required bool dedupDirect}) {
      if (raw is! Map<String, dynamic>) return null;
      final title = (raw['title'] ?? '').toString().trim();
      if (title.isEmpty) return null;
      if (dedupDirect && existingDirectTitles.contains(title)) return null;
      if (dedupDirect) existingDirectTitles.add(title);

      final id = 'node_${_uuid.v4().substring(0, 8)}';
      final rawChildren = raw['children'];
      final childIds = <String>[];
      if (rawChildren is List) {
        for (final child in rawChildren) {
          final cid = insertNode(child, id, dedupDirect: false);
          if (cid != null) childIds.add(cid);
        }
      }
      final isDone = raw['isDone'] == true;
      final isTask = raw['isTask'] is bool ? raw['isTask'] as bool : isDone;
      updatedNodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: title,
        note: (raw['note'] ?? '').toString().trim(),
        isTask: isTask,
        isDone: isDone,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (final item in rawList) {
      final newId = insertNode(item, parentId, dedupDirect: true);
      if (newId != null) createdIds.add(newId);
    }

    if (createdIds.isNotEmpty) {
      updatedNodes[parentId] = parent.copyWith(
        isCollapsed: false,
        childrenIds: <String>[...parent.childrenIds, ...createdIds],
        updatedAt: now,
      );
      _commitMutation(project.copyWith(nodes: updatedNodes, updatedAt: now));
    }

    return <String, dynamic>{
      'ok': true,
      'parentNodeId': parentId,
      'addedCount': createdIds.length,
      'createdNodeIds': createdIds,
    };
  }

  /// 更新 AI 接口配置并仅保存在本机偏好，不写入导图 JSON 文件。
  void updateAiConfig(AiConfig next) {
    _aiConfig = next.copyWith(
      baseUrl: next.baseUrl.trim(),
      apiKey: next.apiKey.trim(),
      model: next.model.trim(),
      temperature: next.temperature.clamp(0.0, 1.5),
    );
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 测试当前 AI 配置连通性。
  Future<String> testAiConnection() => _aiService.testConnection(_aiConfig);

  /// 组装某个节点的紧凑上下文，供 AI 拆解与节点对话使用。
  String buildNodeContextSummary(String nodeId) {
    final project = _activeProject;
    if (project == null) return '';
    final node = project.nodes[nodeId];
    if (node == null) return '';

    final path = <String>[];
    var cursor = node;
    var guard = 0;
    while (guard++ < 32) {
      path.insert(0, extractPlainFirstLine(cursor.title));
      final pid = cursor.parentId;
      if (pid == null) break;
      final parent = project.nodes[pid];
      if (parent == null) break;
      cursor = parent;
    }

    final buffer = StringBuffer()
      ..writeln('项目名称：${project.name}')
      ..writeln('节点路径：${path.join(' > ')}')
      ..writeln('当前节点：${node.title.trim()}');

    if (node.isTask) {
      buffer.writeln('任务状态：${node.isDone ? '已完成' : '待完成'}');
    }
    if (node.dueDate != null && node.dueDate!.trim().isNotEmpty) {
      buffer.writeln('截止日期：${node.dueDate!.trim()}');
    }
    if (node.hasNote) {
      final clipped = node.note.trim().length > 600
          ? '${node.note.trim().substring(0, 600)}...'
          : node.note.trim();
      buffer.writeln('节点备注：\n$clipped');
    }
    if (node.attachments.isNotEmpty) {
      final names = node.attachments.map((a) => a.name).take(6).join('、');
      buffer.writeln('已挂载附件：$names');
    }

    if (node.parentId != null) {
      final parent = project.nodes[node.parentId!];
      if (parent != null) {
        final siblings = parent.childrenIds
            .where((id) => id != node.id)
            .map((id) => project.nodes[id])
            .whereType<MindNode>()
            .map((n) => extractPlainFirstLine(n.title))
            .take(8)
            .toList();
        if (siblings.isNotEmpty) {
          buffer.writeln('同级节点：${siblings.join('、')}');
        }
      }
    }

    if (node.childrenIds.isNotEmpty) {
      final children = node.childrenIds
          .map((id) => project.nodes[id])
          .whereType<MindNode>()
          .map((n) => extractPlainFirstLine(n.title))
          .take(12)
          .toList();
      if (children.isNotEmpty) {
        buffer.writeln('已有子节点：${children.join('、')}');
      }
    }

    return buffer.toString().trim();
  }

  /// 一句话调用 AI 生成完整初始项目导图，并切换打开该新项目。
  Future<MindMapProject> generateProjectFromAi({
    required String prompt,
  }) async {
    if (_isAiGeneratingMap) {
      throw const AiServiceException('正在生成导图，请稍候...');
    }
    _isAiGeneratingMap = true;
    _safeNotify();
    try {
      final draft = await _aiService.generateMindMap(
        _aiConfig,
        prompt: prompt,
      );
      final project = _buildProjectFromDraft(draft);
      await flushSave();
      await _persistNewProject(project, switchToIt: true);
      _activeProject = project;
      _setSingleSelectionInternal(project.rootNodeId);
      editingNodeId = null;
      _undoStack.clear();
      _redoStack.clear();
      _safeNotify();
      return project;
    } finally {
      _isAiGeneratingMap = false;
      _safeNotify();
    }
  }

  MindMapProject _buildProjectFromDraft(AiDraftNode rootDraft) {
    final now = DateTime.now().toUtc();
    final rootId = 'node_${_uuid.v4().substring(0, 8)}';
    final nodes = <String, MindNode>{};

    String addDraft(
      AiDraftNode draft, {
      required String? parentId,
      required int depth,
      String? forcedId,
    }) {
      final id = forcedId ?? 'node_${_uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final child in draft.children) {
        final childId = addDraft(
          child,
          parentId: id,
          depth: depth + 1,
        );
        childIds.add(childId);
      }

      // 保持默认样式，让整图自动跟随画布配色方案与彩虹分支着色，后续切换配色也能一键联动
      nodes[id] = MindNode(
        id: id,
        parentId: parentId,
        title: draft.title.isEmpty ? '新主题' : draft.title,
        note: draft.note,
        isTask: depth >= 2 && draft.children.isEmpty ? true : draft.isTask,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    addDraft(rootDraft, parentId: null, depth: 0, forcedId: rootId);
    final projectName = extractPlainFirstLine(rootDraft.title);
    return MindMapProject(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: projectName.isEmpty ? 'AI 生成项目' : projectName,
      rootNodeId: rootId,
      nodes: nodes,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// 结合当前上下文，用 AI 将指定节点一键拆解为可执行子任务（一步可撤销）。
  Future<int> decomposeNodeWithAi(
    String nodeId, {
    String? instruction,
  }) async {
    final project = _activeProject;
    final target = project?.nodes[nodeId];
    if (project == null || target == null) return 0;
    if (_aiDecomposingNodeIds.contains(nodeId)) return 0;

    final contextSummary = buildNodeContextSummary(nodeId);
    _aiDecomposingNodeIds.add(nodeId);
    _safeNotify();
    try {
      final drafts = await _aiService.decomposeNode(
        _aiConfig,
        contextSummary: contextSummary,
        nodeTitle: extractPlainFirstLine(target.title),
        instruction: instruction,
      );
      return _appendDraftSubtrees(nodeId, drafts);
    } finally {
      _aiDecomposingNodeIds.remove(nodeId);
      _safeNotify();
    }
  }

  /// 将一组 AI 草稿树挂载到指定父节点下，支持单步撤销。
  int _appendDraftSubtrees(
    String parentId,
    List<AiDraftNode> drafts, {
    bool selectInserted = false,
  }) {
    final project = _activeProject;
    final parent = project?.nodes[parentId];
    if (project == null || parent == null || drafts.isEmpty) return 0;

    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    final newTopIds = <String>[];

    String insertDraft(AiDraftNode draft, String pid) {
      final id = 'node_${_uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final child in draft.children) {
        childIds.add(insertDraft(child, id));
      }
      updatedNodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: draft.title.isEmpty ? '新子任务' : draft.title,
        note: draft.note,
        isTask: draft.isTask,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (final draft in drafts) {
      if (draft.title.trim().isEmpty) continue;
      newTopIds.add(insertDraft(draft, parentId));
    }
    if (newTopIds.isEmpty) return 0;

    updatedNodes[parentId] = parent.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...parent.childrenIds, ...newTopIds],
      updatedAt: now,
    );

    _commitMutation(
      project.copyWith(nodes: updatedNodes, updatedAt: now),
    );
    if (selectInserted) {
      setSelectedNodes(newTopIds.toSet(), primaryId: newTopIds.first);
    }
    return newTopIds.length;
  }

  /// 将 AI 对话中的某条回复一键提取为指定节点的子节点（一步可撤销）。
  int convertAiReplyToChildNodes(
    String parentNodeId,
    String replyContent, {
    bool asTasks = false,
  }) {
    final drafts = extractChildDraftsFromReply(
      replyContent,
      defaultIsTask: asTasks,
    );
    return _appendDraftSubtrees(parentNodeId, drafts);
  }

  /// 懒加载某个节点的独立 AI 对话历史（存储在 `chats/<nodeId>.json`）。
  Future<List<ChatMessage>> ensureNodeChatLoaded(String nodeId) async {
    if (_loadedChatNodeIds.contains(nodeId)) {
      return nodeChatMessages(nodeId);
    }
    _loadedChatNodeIds.add(nodeId);
    try {
      final history = await _storage.loadNodeChat(nodeId);
      if (history != null && history.messages.isNotEmpty) {
        _nodeChats[nodeId] = List<ChatMessage>.from(history.messages);
        _safeNotify();
      } else {
        _nodeChats.putIfAbsent(nodeId, () => <ChatMessage>[]);
      }
    } catch (_) {
      _nodeChats.putIfAbsent(nodeId, () => <ChatMessage>[]);
    }
    return nodeChatMessages(nodeId);
  }

  /// 在指定节点下发送一条 AI 对话消息并落盘保存。
  Future<ChatMessage> sendNodeChatMessage(
    String nodeId,
    String userText,
  ) async {
    final cleaned = userText.trim();
    if (cleaned.isEmpty) {
      throw const AiServiceException('请输入想讨论的问题');
    }
    if (_aiChatSendingNodeIds.contains(nodeId)) {
      throw const AiServiceException('AI 正在思考上一条回复，请稍候');
    }
    await ensureNodeChatLoaded(nodeId);

    final priorHistory = List<ChatMessage>.from(
      _nodeChats[nodeId] ?? const <ChatMessage>[],
    );
    final userMsg = ChatMessage(
      id: 'msg_${_uuid.v4().substring(0, 8)}',
      role: 'user',
      content: cleaned,
      createdAt: DateTime.now().toUtc(),
    );

    _nodeChats[nodeId] = <ChatMessage>[...priorHistory, userMsg];
    _aiChatSendingNodeIds.add(nodeId);
    _safeNotify();

    try {
      final replyText = await _aiService.chatWithNode(
        _aiConfig,
        contextSummary: buildNodeContextSummary(nodeId),
        history: priorHistory,
        userMessage: cleaned,
      );
      final assistantMsg = ChatMessage(
        id: 'msg_${_uuid.v4().substring(0, 8)}',
        role: 'assistant',
        content: replyText,
        createdAt: DateTime.now().toUtc(),
      );
      final updatedList = <ChatMessage>[
        ...priorHistory,
        userMsg,
        assistantMsg,
      ];
      _nodeChats[nodeId] = updatedList;
      await _storage.saveNodeChat(
        NodeChatHistory(
          nodeId: nodeId,
          messages: updatedList,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      return assistantMsg;
    } catch (_) {
      // 发送失败时回滚未发出的用户消息，避免污染历史记录
      _nodeChats[nodeId] = priorHistory;
      rethrow;
    } finally {
      _aiChatSendingNodeIds.remove(nodeId);
      _safeNotify();
    }
  }

  /// 清空某个节点的 AI 对话记录。
  Future<void> clearNodeChat(String nodeId) async {
    _nodeChats[nodeId] = <ChatMessage>[];
    _loadedChatNodeIds.add(nodeId);
    _safeNotify();
    try {
      await _storage.saveNodeChat(
        NodeChatHistory(
          nodeId: nodeId,
          messages: const <ChatMessage>[],
          updatedAt: DateTime.now().toUtc(),
        ),
      );
    } catch (_) {
      // 忽略落盘失败
    }
  }

  void setThemeMode(ThemeMode mode) {
    if (themeMode == mode) return;
    themeMode = mode;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void toggleThemeMode() {
    setThemeMode(
      themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  void setSurfaceLightingEnabled(bool enabled) {
    if (_surfaceLightingEnabled == enabled) return;
    _surfaceLightingEnabled = enabled;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setSurfaceFinish(AetherFinish finish) {
    if (_surfaceFinish == finish) return;
    _surfaceFinish = finish;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setTactileMotionEnabled(bool enabled) {
    if (_tactileMotionEnabled == enabled) return;
    _tactileMotionEnabled = enabled;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setDensity(AetherDensity value) {
    if (_density == value) return;
    _density = value;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setAccentSeed(Color color) {
    if (_accentSeed.toARGB32() == color.toARGB32()) return;
    _accentSeed = color;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setUiScale(double scale) {
    final clamped = (scale.clamp(0.75, 1.50) * 100).round() / 100.0;
    if ((_uiScale - clamped).abs() < 0.001) return;
    _uiScale = clamped;
    uiScaleListenable.value = clamped;
    _scheduleAppearanceSave();
  }

  void resetAppearanceSettings() {
    themeMode = ThemeMode.light;
    _surfaceLightingEnabled = true;
    _surfaceFinish = AetherFinish.dynamic;
    _tactileMotionEnabled = true;
    _density = AetherDensity.standard;
    _accentSeed = _defaultAccentSeed;
    _uiScale = 1.0;
    uiScaleListenable.value = 1.0;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 仅切换当前的“拖动工具模式”，不会影响已有节点各自的自动/自由定位状态。
  void setLayoutMode(LayoutMode mode) {
    final project = _activeProject;
    if (project == null || project.layoutMode == mode) return;
    _activeProject = project.copyWith(layoutMode: mode);
    _scheduleSave();
    notifyListeners();
  }

  /// 新增子节点，返回新节点 ID。
  String? addChildNode(String parentId, {bool startEdit = true}) {
    final project = _activeProject;
    if (project == null) return null;
    final parent = project.nodes[parentId];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${_uuid.v4().substring(0, 8)}';
    final newNode = MindNode(
      id: newId,
      parentId: parentId,
      title: '新主题',
      createdAt: now,
      updatedAt: now,
    );

    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[newId] = newNode;
    nodes[parentId] = parent.copyWith(
      childrenIds: <String>[...parent.childrenIds, newId],
      isCollapsed: false,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    if (startEdit) {
      editingNodeId = newId;
    }
    notifyListeners();
    return newId;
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

  /// 全选当前所有可见节点（忽略被折叠隐藏的子孙）。
  void selectAllVisibleNodes() {
    final project = _activeProject;
    if (project == null) return;
    final visible = <String>{};
    void walk(String id) {
      if (!visible.add(id)) return;
      final node = project.nodes[id];
      if (node == null || node.isCollapsed) return;
      for (final cid in node.childrenIds) {
        if (project.nodes.containsKey(cid)) walk(cid);
      }
    }

    walk(project.rootNodeId);
    setSelectedNodes(visible, primaryId: selectedNodeId ?? project.rootNodeId);
  }

  /// 展开整张导图所有被折叠的分支。
  void expandAllNodes() {
    final project = _activeProject;
    if (project == null) return;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final entry in project.nodes.entries) {
      if (entry.value.isCollapsed) {
        nodes[entry.key] = entry.value.copyWith(
          isCollapsed: false,
          updatedAt: now,
        );
        changed = true;
      }
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 折叠到一级分支（保留根节点展开，折叠所有带子节点的一级主题）。
  void collapseToLevelOne() {
    final project = _activeProject;
    if (project == null) return;
    final root = project.rootNode;
    if (root == null) return;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    if (root.isCollapsed) {
      nodes[root.id] = root.copyWith(isCollapsed: false, updatedAt: now);
      changed = true;
    }
    for (final cid in root.childrenIds) {
      final child = project.nodes[cid];
      if (child != null && child.hasChildren && !child.isCollapsed) {
        nodes[cid] = child.copyWith(isCollapsed: true, updatedAt: now);
        changed = true;
      }
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 在空白画布双击或右键指定坐标处创建独立「自由主题」（不连线到根节点，可自由生发独立分支）。
  String? addFloatingNodeAt(
    Offset relativeToRoot, {
    String title = '自由主题',
    bool startEdit = true,
  }) {
    final project = _activeProject;
    final root = project?.rootNode;
    if (project == null || root == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${_uuid.v4().substring(0, 8)}';
    final newNode = MindNode(
      id: newId,
      parentId: root.id,
      title: title.trim().isEmpty ? '自由主题' : title.trim(),
      freePosition: relativeToRoot,
      style: const NodeStyle(edgeStyle: EdgeStyle.none),
      createdAt: now,
      updatedAt: now,
    );

    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[newId] = newNode;
    nodes[root.id] = root.copyWith(
      childrenIds: <String>[...root.childrenIds, newId],
      isCollapsed: false,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    if (startEdit) {
      editingNodeId = newId;
    }
    notifyListeners();
    return newId;
  }

  /// 在选中节点（或多选的同级节点）外侧包裹一层新父节点（Shift+Tab）。
  String? insertParentNode(String nodeId, {bool startEdit = true}) {
    final project = _activeProject;
    if (project == null) return null;
    final primary = project.nodes[nodeId];
    if (primary == null || primary.parentId == null) return null;
    final oldParent = project.nodes[primary.parentId!];
    if (oldParent == null) return null;

    // 若多选了同一父节点下的多个同级节点，则一次性全部套进新父节点
    final selectedTargets = (selectedCount > 1 && isNodeSelected(nodeId))
        ? oldParent.childrenIds
            .where((cid) => _selectedNodeIds.contains(cid))
            .toList()
        : <String>[nodeId];
    if (selectedTargets.isEmpty) return null;

    final now = DateTime.now().toUtc();
    final newParentId = 'node_${_uuid.v4().substring(0, 8)}';
    final firstIdx = oldParent.childrenIds.indexOf(selectedTargets.first);
    final updatedParentChildren = List<String>.from(oldParent.childrenIds)
      ..removeWhere(selectedTargets.contains);
    final insertAt = firstIdx.clamp(0, updatedParentChildren.length);
    updatedParentChildren.insert(insertAt, newParentId);

    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[newParentId] = MindNode(
      id: newParentId,
      parentId: oldParent.id,
      childrenIds: selectedTargets,
      title: '新主题',
      freePosition: selectedTargets.length == 1 ? primary.freePosition : null,
      createdAt: now,
      updatedAt: now,
    );
    for (final childId in selectedTargets) {
      final child = project.nodes[childId];
      if (child == null) continue;
      nodes[childId] = child.copyWith(
        parentId: newParentId,
        freePosition: null,
        style: child.style.edgeStyle == EdgeStyle.none
            ? child.style.copyWith(edgeStyle: null)
            : child.style,
        updatedAt: now,
      );
    }
    nodes[oldParent.id] = oldParent.copyWith(
      childrenIds: updatedParentChildren,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newParentId);
    if (startEdit) {
      editingNodeId = newParentId;
    }
    notifyListeners();
    return newParentId;
  }

  /// 同级顺序上移/下移（Alt+↑ / Alt+↓）。
  bool reorderNode(String nodeId, int delta) {
    final project = _activeProject;
    if (project == null || delta == 0) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null) return false;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return false;

    final siblings = List<String>.from(parent.childrenIds);
    final oldIdx = siblings.indexOf(nodeId);
    if (oldIdx < 0) return false;
    final nextIdx = (oldIdx + delta).clamp(0, siblings.length - 1);
    if (nextIdx == oldIdx) return false;

    siblings.removeAt(oldIdx);
    siblings.insert(nextIdx, nodeId);

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[parent.id] = parent.copyWith(childrenIds: siblings, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 复制当前选中的节点/子树到内部剪贴板，并返回可同步写入系统剪贴板的 Markdown 文本。
  String? copySelectedNodes() {
    final project = _activeProject;
    if (project == null) return null;
    final roots = topLevelSelectedNodeIds();
    if (roots.isEmpty) return null;

    _CopiedNodeTree capture(String id, Set<String> visited) {
      visited.add(id);
      final n = project.nodes[id]!;
      final children = <_CopiedNodeTree>[];
      for (final cid in n.childrenIds) {
        if (project.nodes.containsKey(cid) && !visited.contains(cid)) {
          children.add(capture(cid, visited));
        }
      }
      return _CopiedNodeTree(
        title: n.title,
        note: n.note,
        isTask: n.isTask,
        isDone: n.isDone,
        dueDate: n.dueDate,
        style: n.style,
        attachments: n.attachments,
        children: children,
      );
    }

    final captured = <_CopiedNodeTree>[];
    for (final id in roots) {
      if (project.nodes.containsKey(id)) {
        captured.add(capture(id, <String>{}));
      }
    }
    if (captured.isEmpty) return null;

    _copiedSubtrees = captured;
    final md = _exportCopiedToMarkdown(captured);
    _lastCopiedPlainText = md;
    return md;
  }

  /// 剪切选中的非根节点/子树：先复制再一步删除。
  String? cutSelectedNodes() {
    final project = _activeProject;
    if (project == null) return null;
    final nonRoot = topLevelSelectedNodeIds(excludeRoot: true);
    if (nonRoot.isEmpty) return null;
    final md = copySelectedNodes();
    if (md == null) return null;
    deleteSelectedNodes();
    return md;
  }

  String _exportCopiedToMarkdown(List<_CopiedNodeTree> trees) {
    final lines = <String>[];
    void writeTree(_CopiedNodeTree tree, int depth) {
      final indent = '  ' * depth;
      final prefix = tree.isTask ? (tree.isDone ? '- [x] ' : '- [ ] ') : '- ';
      final firstLine = tree.title.replaceAll('\r\n', '\n').split('\n').first;
      lines.add('$indent$prefix$firstLine');
      for (final child in tree.children) {
        writeTree(child, depth + 1);
      }
    }

    for (final t in trees) {
      writeTree(t, 0);
    }
    return lines.join('\n');
  }

  /// 将内部剪贴板的完整子树粘贴到指定父节点下（或在空白坐标生成独立自由主题），一步可撤销。
  int pasteInternalSubtrees({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) {
    final project = _activeProject;
    if (project == null || _copiedSubtrees.isEmpty) return 0;

    final isFloating = targetParentId == null && floatingRelativeToRoot != null;
    final parentId = targetParentId ?? project.rootNodeId;
    final parent = project.nodes[parentId];
    if (parent == null) return 0;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final pastedRootIds = <String>[];

    String materialize(
      _CopiedNodeTree tree,
      String pid, {
      Offset? freePos,
      bool detached = false,
    }) {
      final id = 'node_${_uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final c in tree.children) {
        childIds.add(materialize(c, id));
      }
      final nextStyle = detached
          ? tree.style.copyWith(edgeStyle: EdgeStyle.none)
          : (tree.style.edgeStyle == EdgeStyle.none
              ? tree.style.copyWith(edgeStyle: null)
              : tree.style);
      nodes[id] = MindNode(
        id: id,
        parentId: pid,
        childrenIds: childIds,
        title: tree.title,
        note: tree.note,
        isTask: tree.isTask,
        isDone: tree.isDone,
        dueDate: tree.dueDate,
        freePosition: freePos,
        style: nextStyle,
        attachments: tree.attachments,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (var i = 0; i < _copiedSubtrees.length; i++) {
      final pos = isFloating
          ? floatingRelativeToRoot + Offset(0, i * 64.0)
          : null;
      pastedRootIds.add(
        materialize(
          _copiedSubtrees[i],
          parentId,
          freePos: pos,
          detached: isFloating,
        ),
      );
    }

    nodes[parentId] = parent.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...parent.childrenIds, ...pastedRootIds],
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    setSelectedNodes(pastedRootIds.toSet(), primaryId: pastedRootIds.first);
    return pastedRootIds.length;
  }

  /// 按原文将外部 Markdown/文本粘贴为单个节点（支持保留多行 Markdown 原样渲染）。
  String? pasteRawTextAsNode(
    String rawText, {
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return null;
    if (targetParentId == null && floatingRelativeToRoot != null) {
      return addFloatingNodeAt(
        floatingRelativeToRoot,
        title: trimmed,
        startEdit: false,
      );
    }
    final project = _activeProject;
    if (project == null) return null;
    final parentId = targetParentId ?? selectedNodeId ?? project.rootNodeId;
    final parent = project.nodes[parentId];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${_uuid.v4().substring(0, 8)}';
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[newId] = MindNode(
      id: newId,
      parentId: parentId,
      title: trimmed,
      createdAt: now,
      updatedAt: now,
    );
    nodes[parentId] = parent.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...parent.childrenIds, newId],
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    notifyListeners();
    return newId;
  }

  /// 自动分段将外部 Markdown/多行文本拆成多级子节点（支持一步撤销）。
  int pasteMarkdownSplitAsNodes(
    String rawText, {
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return 0;
    final drafts = parseMarkdownOutlineForPaste(trimmed);
    if (drafts.isEmpty) return 0;

    final project = _activeProject;
    if (project == null) return 0;
    final isFloating = targetParentId == null && floatingRelativeToRoot != null;
    final parentId = targetParentId ?? selectedNodeId ?? project.rootNodeId;
    if (!isFloating) {
      final topAdded = _appendDraftSubtrees(
        parentId,
        drafts,
        selectInserted: true,
      );
      return topAdded > 0 ? countDraftNodes(drafts) : 0;
    }

    final root = project.rootNode;
    if (root == null) return 0;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final newTopIds = <String>[];

    String insertDraft(
      AiDraftNode draft,
      String pid, {
      Offset? freePos,
      bool detached = false,
    }) {
      final id = 'node_${_uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final c in draft.children) {
        childIds.add(insertDraft(c, id));
      }
      nodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: draft.title.isEmpty ? '新主题' : draft.title,
        note: draft.note,
        isTask: draft.isTask,
        freePosition: freePos,
        style: detached ? const NodeStyle(edgeStyle: EdgeStyle.none) : const NodeStyle(),
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (var i = 0; i < drafts.length; i++) {
      newTopIds.add(
        insertDraft(
          drafts[i],
          root.id,
          freePos: floatingRelativeToRoot + Offset(0, i * 64.0),
          detached: true,
        ),
      );
    }
    nodes[root.id] = root.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...root.childrenIds, ...newTopIds],
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    setSelectedNodes(newTopIds.toSet(), primaryId: newTopIds.first);
    return countDraftNodes(drafts);
  }

  /// 新增同级节点（支持 `insertBefore: true` 在上方插入；若选中根节点则转为新增子节点）。
  String? addSiblingNode(
    String nodeId, {
    bool startEdit = true,
    bool insertBefore = false,
  }) {
    final project = _activeProject;
    if (project == null) return null;
    final node = project.nodes[nodeId];
    if (node == null) return null;
    if (node.parentId == null) {
      return addChildNode(nodeId, startEdit: startEdit);
    }

    final parent = project.nodes[node.parentId!];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${_uuid.v4().substring(0, 8)}';
    final newNode = MindNode(
      id: newId,
      parentId: parent.id,
      title: '新主题',
      createdAt: now,
      updatedAt: now,
    );

    final siblings = List<String>.from(parent.childrenIds);
    final idx = siblings.indexOf(nodeId);
    if (idx >= 0) {
      siblings.insert(insertBefore ? idx : idx + 1, newId);
    } else {
      siblings.add(newId);
    }

    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[newId] = newNode;
    nodes[parent.id] = parent.copyWith(childrenIds: siblings, updatedAt: now);

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    if (startEdit) {
      editingNodeId = newId;
    }
    notifyListeners();
    return newId;
  }

  void renameNode(String nodeId, String rawTitle) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;

    final trimmed = rawTitle.trim();
    final nextTitle = trimmed.isEmpty ? node.title : trimmed;
    editingNodeId = null;

    if (nextTitle == node.title) {
      notifyListeners();
      return;
    }

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(title: nextTitle, updatedAt: now);

    final nextProjectName = nodeId == project.rootNodeId
        ? extractPlainFirstLine(nextTitle)
        : project.name;
    _commitMutation(
      project.copyWith(name: nextProjectName, nodes: nodes, updatedAt: now),
    );
  }

  /// 更新节点样式（单选或框选多选均一步可撤销）。
  void updateNodeStyle(
    String nodeId,
    NodeStyle Function(NodeStyle current) updater,
  ) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final id in targetIds) {
      final node = project.nodes[id];
      if (node == null) continue;
      final nextStyle = updater(node.style);
      if (nextStyle != node.style) {
        nodes[id] = node.copyWith(style: nextStyle, updatedAt: now);
        changed = true;
      }
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 将当前节点的视觉样式（保留各子节点自身 Emoji）同步到子分支（支持多选批量同步）。
  void applyStyleToSubtree(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;

    for (final rootId in targetIds) {
      final rootNode = project.nodes[rootId];
      if (rootNode == null || rootNode.childrenIds.isEmpty) continue;
      final sourceStyle = rootNode.style;
      final stack = List<String>.from(rootNode.childrenIds);
      final visited = <String>{rootId};

      while (stack.isNotEmpty) {
        final childId = stack.removeLast();
        if (!visited.add(childId)) continue;
        final child = nodes[childId];
        if (child == null) continue;

        final nextStyle = sourceStyle.copyWith(emoji: child.style.emoji);
        if (nextStyle != child.style) {
          nodes[childId] = child.copyWith(style: nextStyle, updatedAt: now);
          changed = true;
        }
        stack.addAll(child.childrenIds);
      }
    }

    if (changed) {
      _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    }
  }

  /// 将选中节点样式恢复为默认（支持多选一步批量重设）。
  void resetNodeStyle(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final id in targetIds) {
      final node = project.nodes[id];
      if (node == null || node.style.isEmpty) continue;
      nodes[id] = node.copyWith(style: const NodeStyle(), updatedAt: now);
      changed = true;
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 记录最近使用过的颜色（去重，最多保留 8 个）。
  void recordRecentColor(String hex) {
    final normalized = hex.trim().toUpperCase();
    if (normalized.isEmpty || !normalized.startsWith('#')) return;
    recentColors.remove(normalized);
    recentColors.insert(0, normalized);
    if (recentColors.length > 8) {
      recentColors.removeRange(8, recentColors.length);
    }
    notifyListeners();
  }

  /// 更新整张画布的全局样式/结构/排版开关。
  void updateCanvasStyle(CanvasStyle Function(CanvasStyle current) updater) {
    final project = _activeProject;
    if (project == null) return;
    final next = updater(project.canvasStyle);
    if (next == project.canvasStyle) return;
    _commitMutation(
      project.copyWith(canvasStyle: next, updatedAt: DateTime.now().toUtc()),
    );
  }

  /// 切换整图配色方案，同时恢复为方案默认画布背景色。
  void applyColorScheme(String schemeId) {
    updateCanvasStyle(
      (cs) => cs.copyWith(colorSchemeId: schemeId, backgroundColorHex: null),
    );
  }

  /// 应用次级节点顶部语义预设（支持多选批量应用，一步可撤销）。
  void applyTopicQuickPreset(String nodeId, TopicQuickPreset preset) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;

    for (final id in targetIds) {
      final node = project.nodes[id];
      if (node == null) continue;
      changed = true;
      switch (preset) {
        case TopicQuickPreset.extremelyImportant:
          nodes[id] = node.copyWith(
            style: node.style.copyWith(
              shape: NodeShape.roundedRect,
              fillMode: NodeFillMode.solid,
              fillColorHex: '#7C3AED',
              borderStyle: NodeBorderStyle.solid,
              borderColorHex: '#5B21B6',
              borderWidth: NodeLineWeight.medium,
              textColorHex: '#FFFFFF',
              fontWeightName: 'bold',
            ),
            updatedAt: now,
          );
        case TopicQuickPreset.important:
          nodes[id] = node.copyWith(
            style: node.style.copyWith(
              shape: NodeShape.roundedRect,
              fillMode: NodeFillMode.solid,
              fillColorHex: '#9D174D',
              borderStyle: NodeBorderStyle.solid,
              borderColorHex: '#831843',
              borderWidth: NodeLineWeight.thin,
              textColorHex: '#FFFFFF',
              fontWeightName: 'medium',
            ),
            updatedAt: now,
          );
        case TopicQuickPreset.crossedOut:
          final nextTitle = isMarkdownFormatActive(
            node.title,
            MdInlineFormat.strikethrough,
          )
              ? node.title
              : toggleMarkdownFormat(node.title, MdInlineFormat.strikethrough);
          nodes[id] = node.copyWith(
            title: nextTitle,
            style: node.style.copyWith(
              fillMode: NodeFillMode.none,
              borderStyle: NodeBorderStyle.dashed,
              borderColorHex: '#9CA3AF',
              borderWidth: NodeLineWeight.thin,
              textColorHex: '#6B7280',
            ),
            updatedAt: now,
          );
        case TopicQuickPreset.defaultStyle:
          final nextTitle = isMarkdownFormatActive(
            node.title,
            MdInlineFormat.strikethrough,
          )
              ? toggleMarkdownFormat(node.title, MdInlineFormat.strikethrough)
              : node.title;
          nodes[id] = node.copyWith(
            title: nextTitle,
            style: const NodeStyle(),
            updatedAt: now,
          );
      }
    }

    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 双向联动：通过面板 `B/I/S/U` 按钮切换节点正文的 Markdown 标记（多选时统一批量开启/关闭）。
  void toggleNodeMarkdownFormat(String nodeId, MdInlineFormat format) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final targetNodes = targetIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .toList();
    if (targetNodes.isEmpty) return;

    final allActive = targetNodes.every(
      (n) => isMarkdownFormatActive(n.title, format),
    );
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var nextProjectName = project.name;
    var changed = false;

    for (final node in targetNodes) {
      final active = isMarkdownFormatActive(node.title, format);
      final shouldToggle = allActive ? active : !active;
      if (!shouldToggle) continue;
      final nextTitle = toggleMarkdownFormat(node.title, format);
      if (nextTitle == node.title) continue;
      nodes[node.id] = node.copyWith(title: nextTitle, updatedAt: now);
      if (node.id == project.rootNodeId) {
        nextProjectName = extractPlainFirstLine(nextTitle);
      }
      changed = true;
    }

    if (!changed) return;
    _commitMutation(
      project.copyWith(name: nextProjectName, nodes: nodes, updatedAt: now),
    );
  }

  /// 将当前节点的编号格式批量应用到同一父节点下的所有并列主题。
  void applyNumberingToSiblings(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null) return;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return;

    final numbering = node.style.numberingStyle ?? NodeNumberingStyle.none;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;

    for (final siblingId in parent.childrenIds) {
      final sibling = project.nodes[siblingId];
      if (sibling == null) continue;
      if (sibling.style.numberingStyle != numbering) {
        nodes[siblingId] = sibling.copyWith(
          style: sibling.style.copyWith(numberingStyle: numbering),
          updatedAt: now,
        );
        changed = true;
      }
    }

    if (changed) {
      _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    }
  }

  void updateNodeDetails({
    required String nodeId,
    required String note,
    required String? dueDate,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final normalizedDate = (dueDate == null || dueDate.trim().isEmpty)
        ? null
        : dueDate.trim();
    if (node.note == note && node.dueDate == normalizedDate) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      note: note,
      dueDate: normalizedDate,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 为节点挂载本地文件或在线链接附件（支持撤销重做与自动防抖存盘）。
  void addNodeAttachment(
    String nodeId, {
    required String name,
    String? localPath,
    String? webFallbackUrl,
    String? mimeType,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final trimmedName = name.trim();
    final trimmedPath = localPath?.trim();
    final trimmedUrl = webFallbackUrl?.trim();
    if (trimmedName.isEmpty) return;

    // 避免同一节点重复挂载完全相同的本地路径
    if (trimmedPath != null &&
        trimmedPath.isNotEmpty &&
        node.attachments.any((a) => a.localPath == trimmedPath)) {
      return;
    }

    final ref = AttachmentRef(
      id: 'att_${_uuid.v4().substring(0, 8)}',
      name: trimmedName,
      localPath:
          (trimmedPath == null || trimmedPath.isEmpty) ? null : trimmedPath,
      webFallbackUrl:
          (trimmedUrl == null || trimmedUrl.isEmpty) ? null : trimmedUrl,
      mimeType: mimeType,
    );
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      attachments: <AttachmentRef>[...node.attachments, ref],
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void removeNodeAttachment(String nodeId, String attachmentId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final next =
        node.attachments.where((a) => a.id != attachmentId).toList();
    if (next.length == node.attachments.length) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      attachments: next,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void toggleTask(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final targetNodes = targetIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .toList();
    if (targetNodes.isEmpty) return;

    final nextIsTask = targetNodes.any((n) => !n.isTask);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final node in targetNodes) {
      nodes[node.id] = node.copyWith(
        isTask: nextIsTask,
        isDone: nextIsTask ? node.isDone : false,
        updatedAt: now,
      );
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void toggleDone(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || !node.isTask) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(isDone: !node.isDone, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void toggleCollapse(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    final expandable = targetIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .where((n) => n.childrenIds.isNotEmpty)
        .toList();
    if (expandable.isEmpty) return;

    final nextCollapsed = expandable.any((n) => !n.isCollapsed);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final node in expandable) {
      nodes[node.id] = node.copyWith(
        isCollapsed: nextCollapsed,
        updatedAt: now,
      );
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 复制整棵子树到当前节点正下方。
  String? duplicateSubtree(String nodeId) {
    final project = _activeProject;
    if (project == null) return null;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null) return null;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);

    String cloneBranch(String sourceId, String newParentId, bool isTopClone) {
      final src = project.nodes[sourceId]!;
      final cloneId = 'node_${_uuid.v4().substring(0, 8)}';
      final clonedChildren = <String>[];
      for (final childId in src.childrenIds) {
        if (project.nodes.containsKey(childId)) {
          clonedChildren.add(cloneBranch(childId, cloneId, false));
        }
      }
      nodes[cloneId] = src.copyWith(
        id: cloneId,
        parentId: newParentId,
        childrenIds: clonedChildren,
        title: isTopClone ? '${src.title} (副本)' : src.title,
        freePosition: null,
        createdAt: now,
        updatedAt: now,
      );
      return cloneId;
    }

    final newRootId = cloneBranch(nodeId, parent.id, true);
    final siblings = List<String>.from(parent.childrenIds);
    final idx = siblings.indexOf(nodeId);
    if (idx >= 0) {
      siblings.insert(idx + 1, newRootId);
    } else {
      siblings.add(newRootId);
    }
    nodes[parent.id] = parent.copyWith(childrenIds: siblings, updatedAt: now);

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newRootId);
    notifyListeners();
    return newRootId;
  }

  /// 批量删除当前框选的所有非根节点（支持一步 Ctrl+Z 撤销）。
  bool deleteSelectedNodes() {
    final project = _activeProject;
    if (project == null) return false;
    final candidates = <String>{
      ..._selectedNodeIds,
      ?selectedNodeId,
    }.where((id) {
      final n = project.nodes[id];
      return n != null && n.parentId != null;
    }).toList();

    if (candidates.isEmpty) return false;
    if (candidates.length == 1) return deleteNode(candidates.first);

    final toRemove = <String>{};
    void collect(String id) {
      if (!toRemove.add(id)) return;
      final n = project.nodes[id];
      if (n == null) return;
      for (final childId in n.childrenIds) {
        collect(childId);
      }
    }

    for (final id in candidates) {
      collect(id);
    }

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes)
      ..removeWhere((key, _) => toRemove.contains(key));

    for (final entry in nodes.entries.toList()) {
      final remainingChildren = entry.value.childrenIds
          .where((cid) => !toRemove.contains(cid))
          .toList();
      if (remainingChildren.length != entry.value.childrenIds.length) {
        nodes[entry.key] = entry.value.copyWith(
          childrenIds: remainingChildren,
          updatedAt: now,
        );
      }
    }

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    if (editingNodeId != null && toRemove.contains(editingNodeId)) {
      editingNodeId = null;
    }
    _setSingleSelectionInternal(null);
    notifyListeners();
    return true;
  }

  /// 删除节点及其所有子孙节点（根节点受保护不可删除）。
  bool deleteNode(String nodeId) {
    final project = _activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null) return false;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return false;

    final toRemove = <String>{};
    void collect(String id) {
      if (!toRemove.add(id)) return;
      final n = project.nodes[id];
      if (n == null) return;
      for (final childId in n.childrenIds) {
        collect(childId);
      }
    }

    collect(nodeId);

    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final id in toRemove) {
      nodes.remove(id);
    }

    final siblings = List<String>.from(parent.childrenIds);
    final oldIndex = siblings.indexOf(nodeId);
    siblings.remove(nodeId);

    final now = DateTime.now().toUtc();
    nodes[parent.id] = parent.copyWith(childrenIds: siblings, updatedAt: now);

    String nextSelected = parent.id;
    if (siblings.isNotEmpty && oldIndex >= 0) {
      nextSelected = siblings[oldIndex.clamp(0, siblings.length - 1)];
    }

    if (editingNodeId != null && toRemove.contains(editingNodeId)) {
      editingNodeId = null;
    }
    _setSingleSelectionInternal(nextSelected);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 防循环检查：判断 [candidateId] 是否位于 [ancestorId] 的子树中。
  bool isDescendant(String ancestorId, String candidateId) {
    final project = _activeProject;
    if (project == null) return false;
    final stack = <String>[ancestorId];
    final visited = <String>{};
    while (stack.isNotEmpty) {
      final currentId = stack.removeLast();
      if (!visited.add(currentId)) continue;
      final current = project.nodes[currentId];
      if (current == null) continue;
      for (final childId in current.childrenIds) {
        if (childId == candidateId) return true;
        stack.add(childId);
      }
    }
    return false;
  }

  /// 自动排版模式下移动节点：支持拖至目标上下边缘排序，或拖至中间变更父节点。
  bool moveNode(String draggedId, String targetId, DropZone zone) {
    final project = _activeProject;
    if (project == null) return false;
    if (draggedId == project.rootNodeId || draggedId == targetId) return false;
    if (isDescendant(draggedId, targetId)) return false;

    final dragged = project.nodes[draggedId];
    final target = project.nodes[targetId];
    if (dragged == null || target == null || dragged.parentId == null) {
      return false;
    }

    // 根节点只允许作为父节点拖入中间区域。
    final effectiveZone =
        targetId == project.rootNodeId ? DropZone.inside : zone;

    final oldParent = project.nodes[dragged.parentId!];
    if (oldParent == null) return false;

    final nodes = Map<String, MindNode>.from(project.nodes);
    final now = DateTime.now().toUtc();

    // 先从原父节点移除
    final oldChildren = List<String>.from(oldParent.childrenIds)
      ..remove(draggedId);
    nodes[oldParent.id] = oldParent.copyWith(
      childrenIds: oldChildren,
      updatedAt: now,
    );

    if (effectiveZone == DropZone.inside) {
      final freshTarget = nodes[targetId]!;
      final targetChildren = List<String>.from(freshTarget.childrenIds)
        ..remove(draggedId)
        ..add(draggedId);
      if (!dragged.isFreePositioned &&
          targetId == oldParent.id &&
          _sameStringList(targetChildren, oldParent.childrenIds)) {
        return false;
      }
      nodes[targetId] = freshTarget.copyWith(
        childrenIds: targetChildren,
        isCollapsed: false,
        updatedAt: now,
      );
      nodes[draggedId] = dragged.copyWith(
        parentId: targetId,
        freePosition: null,
        style: dragged.style.edgeStyle == EdgeStyle.none
            ? dragged.style.copyWith(edgeStyle: null)
            : dragged.style,
        updatedAt: now,
      );
    } else {
      final newParentId = target.parentId!;
      final newParent = nodes[newParentId]!;
      final newChildren = List<String>.from(newParent.childrenIds);
      var targetIdx = newChildren.indexOf(targetId);
      if (targetIdx < 0) {
        newChildren.add(draggedId);
      } else {
        if (effectiveZone == DropZone.below) {
          targetIdx += 1;
        }
        newChildren.insert(targetIdx, draggedId);
      }
      if (!dragged.isFreePositioned &&
          newParentId == oldParent.id &&
          _sameStringList(newChildren, oldParent.childrenIds)) {
        return false;
      }
      nodes[newParentId] = newParent.copyWith(
        childrenIds: newChildren,
        updatedAt: now,
      );
      nodes[draggedId] = dragged.copyWith(
        parentId: newParentId,
        freePosition: null,
        style: dragged.style.edgeStyle == EdgeStyle.none
            ? dragged.style.copyWith(edgeStyle: null)
            : dragged.style,
        updatedAt: now,
      );
    }

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 自动排版模式下批量移动多个选中节点到目标落点（一步可撤销，自动防循环嵌套）。
  bool moveNodes(List<String> draggedIds, String targetId, DropZone zone) {
    final project = _activeProject;
    if (project == null || draggedIds.isEmpty) return false;
    final valid = draggedIds.where((id) {
      if (id == project.rootNodeId || id == targetId) return false;
      if (isDescendant(id, targetId)) return false;
      final n = project.nodes[id];
      return n != null && n.parentId != null;
    }).toList();
    if (valid.isEmpty) return false;
    if (valid.length == 1) return moveNode(valid.first, targetId, zone);

    final target = project.nodes[targetId];
    if (target == null) return false;
    final effectiveZone =
        targetId == project.rootNodeId ? DropZone.inside : zone;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final validSet = valid.toSet();

    // 1. 从各自原父节点移除
    for (final id in valid) {
      final pid = nodes[id]!.parentId!;
      final oldParent = nodes[pid];
      if (oldParent == null) continue;
      nodes[pid] = oldParent.copyWith(
        childrenIds: oldParent.childrenIds
            .where((cid) => !validSet.contains(cid))
            .toList(),
        updatedAt: now,
      );
    }

    // 2. 插入新父节点目标位置
    final newParentId =
        effectiveZone == DropZone.inside ? targetId : target.parentId!;
    final newParent = nodes[newParentId]!;
    final nextChildren = List<String>.from(newParent.childrenIds);
    if (effectiveZone == DropZone.inside) {
      nextChildren.addAll(valid);
    } else {
      var idx = nextChildren.indexOf(targetId);
      if (idx < 0) {
        nextChildren.addAll(valid);
      } else {
        if (effectiveZone == DropZone.below) idx += 1;
        nextChildren.insertAll(idx, valid);
      }
    }
    nodes[newParentId] = newParent.copyWith(
      childrenIds: nextChildren,
      isCollapsed: effectiveZone == DropZone.inside ? false : newParent.isCollapsed,
      updatedAt: now,
    );

    for (final id in valid) {
      final n = nodes[id]!;
      nodes[id] = n.copyWith(
        parentId: newParentId,
        freePosition: null,
        style: n.style.edgeStyle == EdgeStyle.none
            ? n.style.copyWith(edgeStyle: null)
            : n.style,
        updatedAt: now,
      );
    }

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 开始自由拖动：支持单节点或多选节点同步拖动，只有移动超过阈值才锁定自由定位。
  void beginFreeDrag(
    String nodeId,
    Offset initialRelativePosition, {
    Map<String, Offset>? multiOrigins,
  }) {
    _freeDragStartSnapshot = _activeProject;
    _freeDragNodeId = nodeId;
    _freeDragOrigins = multiOrigins != null && multiOrigins.length > 1
        ? Map<String, Offset>.from(multiOrigins)
        : <String, Offset>{nodeId: initialRelativePosition};
    _freeDragAccumulatedDelta = Offset.zero;
    _freeDragActivated = false;
  }

  /// 自由拖动过程中实时更新该节点（或多选顶层节点）相对于各自父节点的坐标偏移。
  void updateFreePositionLive(String nodeId, Offset worldDelta) {
    final project = _activeProject;
    if (project == null || _freeDragNodeId != nodeId) return;
    if (worldDelta == Offset.zero) return;

    _freeDragAccumulatedDelta += worldDelta;
    if (!_freeDragActivated &&
        _freeDragAccumulatedDelta.distance < _freeDragActivationThreshold) {
      return;
    }

    _freeDragActivated = true;
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final entry in _freeDragOrigins.entries) {
      final target = project.nodes[entry.key];
      if (target == null) continue;
      nodes[entry.key] = target.copyWith(
        freePosition: entry.value + _freeDragAccumulatedDelta,
      );
      changed = true;
    }
    if (!changed) return;
    _activeProject = project.copyWith(nodes: nodes);
    notifyListeners();
  }

  /// 结束自由拖动：若确实发生拖动，合并为一条撤销记录并触发防抖保存。
  void endFreeDrag() {
    final snapshot = _freeDragStartSnapshot;
    final project = _activeProject;
    final activated = _freeDragActivated;
    _freeDragStartSnapshot = null;
    _freeDragNodeId = null;
    _freeDragOrigins = const <String, Offset>{};
    _freeDragAccumulatedDelta = Offset.zero;
    _freeDragActivated = false;
    if (!activated || snapshot == null || project == null) return;

    final stamped = project.copyWith(updatedAt: DateTime.now().toUtc());
    _activeProject = stamped;
    _pushUndo(snapshot);
    _redoStack.clear();
    _updateIndexSummaryFor(stamped);
    _scheduleSave();
    notifyListeners();
  }

  /// 将单个自由定位节点恢复为自动排版。
  void resetNodeToAutoLayout(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || !node.isFreePositioned) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(freePosition: null, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 全部归位：清除所有节点的自由坐标锁定，恢复整齐自动树排。
  void resetFreePositions() {
    final project = _activeProject;
    if (project == null || !hasAnyFreePositionedNodes) return;

    final now = DateTime.now().toUtc();
    final nodes = <String, MindNode>{};
    for (final entry in project.nodes.entries) {
      nodes[entry.key] = !entry.value.isFreePositioned
          ? entry.value
          : entry.value.copyWith(freePosition: null, updatedAt: now);
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void undo() {
    if (_undoStack.isEmpty || _activeProject == null) return;
    final previous = _undoStack.removeLast();
    _redoStack.add(_activeProject!);
    _activeProject = previous;
    editingNodeId = null;
    if (selectedNodeId != null && !previous.nodes.containsKey(selectedNodeId)) {
      _setSingleSelectionInternal(previous.rootNodeId);
    } else {
      _selectedNodeIds.removeWhere((id) => !previous.nodes.containsKey(id));
    }
    _updateIndexSummaryFor(previous);
    _scheduleSave();
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty || _activeProject == null) return;
    final next = _redoStack.removeLast();
    _undoStack.add(_activeProject!);
    _activeProject = next;
    editingNodeId = null;
    if (selectedNodeId != null && !next.nodes.containsKey(selectedNodeId)) {
      _setSingleSelectionInternal(next.rootNodeId);
    } else {
      _selectedNodeIds.removeWhere((id) => !next.nodes.containsKey(id));
    }
    _updateIndexSummaryFor(next);
    _scheduleSave();
    notifyListeners();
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

    // 向上收集祖先
    var current = project.nodes[selId];
    while (current != null && current.parentId != null) {
      focused.add(current.parentId!);
      current = project.nodes[current.parentId!];
    }

    // 向下收集子孙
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

  void _commitMutation(MindMapProject nextProject) {
    final previous = _activeProject;
    if (previous != null) {
      _pushUndo(previous);
    }
    _redoStack.clear();
    _activeProject = nextProject;
    _updateIndexSummaryFor(nextProject);
    _scheduleSave();
    notifyListeners();
  }

  void _pushUndo(MindMapProject snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > _maxHistoryLength) {
      _undoStack.removeAt(0);
    }
  }

  void _updateIndexSummaryFor(MindMapProject project) {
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

  void _scheduleSave() {
    _hasDirtyChanges = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDebounceDuration, () {
      unawaited(flushSave());
    });
  }

  /// 立即串行把内存中的最新修改写入本地存储；写盘期间若又有新改动会自动再补写一轮。
  Future<void> flushSave() async {
    _saveTimer?.cancel();
    _saveTimer = null;

    while (_inFlightSave != null) {
      await _inFlightSave;
    }
    if (!_hasDirtyChanges || _activeProject == null) return;

    final future = _runFlushLoop();
    _inFlightSave = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightSave, future)) {
        _inFlightSave = null;
      }
    }
  }

  Future<void> _runFlushLoop() async {
    isSaving = true;
    _safeNotify();
    try {
      while (_hasDirtyChanges && _activeProject != null) {
        final projectToSave = _activeProject!;
        final indexToSave = _index;
        // 先清标记，确保写盘期间新发生的编辑会重新置脏并触发补写
        _hasDirtyChanges = false;
        try {
          await _storage.saveProject(projectToSave);
          await _storage.saveIndex(indexToSave);
          lastSaveError = null;
          lastSavedAt = DateTime.now();
        } catch (error) {
          _hasDirtyChanges = true;
          lastSaveError = error.toString();
          break;
        }
      }
    } finally {
      isSaving = false;
      _safeNotify();
    }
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
    _appearanceSaveTimer?.cancel();
    unawaited(_harnessBridge.stop());
    appearanceRevision.dispose();
    uiScaleListenable.dispose();
    super.dispose();
  }
}

class _CopiedNodeTree {
  const _CopiedNodeTree({
    required this.title,
    required this.note,
    required this.isTask,
    required this.isDone,
    required this.dueDate,
    required this.style,
    required this.attachments,
    required this.children,
  });

  final String title;
  final String note;
  final bool isTask;
  final bool isDone;
  final String? dueDate;
  final NodeStyle style;
  final List<AttachmentRef> attachments;
  final List<_CopiedNodeTree> children;
}
