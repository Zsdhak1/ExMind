part of 'mind_map_controller.dart';

/// GitHub 私有库直连同步、防抖自动推送与 SHA 冲突解决扩展。
extension MindMapControllerGitHubSync on MindMapController {
  void updateGitHubSyncConfig(GitHubSyncConfig next) {
    _githubSyncConfig = next;
    _scheduleAppearanceSave();
    _safeNotify();
  }

  Future<String> testGitHubSyncConnection() {
    return _githubSyncService.testConnection(_githubSyncConfig);
  }

  void _scheduleAutoGitHubSync() {
    if (!_githubSyncConfig.enabled ||
        !_githubSyncConfig.autoSyncOnSave ||
        !_githubSyncConfig.isConfigured ||
        _hasPendingSyncConflict) {
      return;
    }
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(const Duration(seconds: 6), () {
      unawaited(pushActiveProjectToGitHub(silent: true));
    });
  }

  /// 将当前活动项目推送到 GitHub（支持 SHA 冲突检测与强制覆盖）。
  Future<GitHubPushResult> pushActiveProjectToGitHub({
    bool forceOverwrite = false,
    bool silent = false,
  }) async {
    final project = _activeProject;
    if (project == null) {
      return const GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        message: '当前无活动项目',
      );
    }
    if (_isSyncingGitHub) {
      return const GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        message: '正在同步中，请稍候',
      );
    }

    _isSyncingGitHub = true;
    _safeNotify();
    try {
      await flushSave();
      final knownSha = _githubSyncConfig.remoteShas[project.id];
      final res = await _githubSyncService.pushProject(
        _githubSyncConfig,
        project,
        knownRemoteSha: knownSha,
        forceOverwrite: forceOverwrite,
      );

      if (res.outcome == GitHubPushOutcome.synced) {
        final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
        if (res.remoteSha != null && res.remoteSha!.isNotEmpty) {
          nextShas[project.id] = res.remoteSha!;
        }
        _pendingSyncConflict = null;
        _githubSyncConfig = _githubSyncConfig.copyWith(
          lastSyncedAt: DateTime.now().toUtc(),
          lastSyncMessage: res.message,
          remoteShas: Map<String, String>.unmodifiable(nextShas),
        );
        _scheduleAppearanceSave();
      } else if (res.outcome == GitHubPushOutcome.conflict) {
        _pendingSyncConflict = res;
        _githubSyncConfig = _githubSyncConfig.copyWith(
          lastSyncMessage: res.message,
        );
        _scheduleAppearanceSave();
      } else if (!silent) {
        _githubSyncConfig = _githubSyncConfig.copyWith(
          lastSyncMessage: res.message,
        );
        _scheduleAppearanceSave();
      }
      return res;
    } catch (e) {
      final msg = '同步异常：$e';
      if (!silent) {
        _githubSyncConfig = _githubSyncConfig.copyWith(lastSyncMessage: msg);
        _scheduleAppearanceSave();
      }
      return GitHubPushResult(outcome: GitHubPushOutcome.failed, message: msg);
    } finally {
      _isSyncingGitHub = false;
      _safeNotify();
    }
  }

  /// 冲突解决：采用云端最新版本覆盖本地当前项目。
  Future<bool> acceptRemoteConflictVersion() async {
    final conflict = _pendingSyncConflict;
    final remoteProject = conflict?.remoteProject;
    if (conflict == null || remoteProject == null) return false;

    final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
    if (conflict.remoteSha != null && conflict.remoteSha!.isNotEmpty) {
      nextShas[remoteProject.id] = conflict.remoteSha!;
    }
    _pendingSyncConflict = null;
    await _storage.saveProject(remoteProject);
    _activeProject = remoteProject;
    _updateIndexSummaryFor(remoteProject);
    await _storage.saveIndex(_index);
    _setSingleSelectionInternal(remoteProject.rootNodeId);
    _undoStack.clear();
    _redoStack.clear();
    _githubSyncConfig = _githubSyncConfig.copyWith(
      lastSyncedAt: DateTime.now().toUtc(),
      lastSyncMessage: '已以云端版本更新「${remoteProject.name}」',
      remoteShas: Map<String, String>.unmodifiable(nextShas),
    );
    _scheduleAppearanceSave();
    _safeNotify();
    return true;
  }

  /// 从 GitHub 私有库拉取全部云端项目并合并入本地工作空间。
  Future<int> pullProjectsFromGitHub() async {
    if (_isSyncingGitHub) return 0;
    _isSyncingGitHub = true;
    _safeNotify();
    try {
      await flushSave();
      final pulled = await _githubSyncService.pullAllProjects(_githubSyncConfig);
      final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
      final summaryMap = <String, ProjectSummary>{
        for (final s in _index.projects) s.id: s,
      };

      for (final item in pulled) {
        final p = item.project;
        await _storage.saveProject(p);
        if (item.remoteSha.isNotEmpty) {
          nextShas[p.id] = item.remoteSha;
        }
        summaryMap[p.id] = ProjectSummary(
          id: p.id,
          name: p.name,
          updatedAt: p.updatedAt,
          nodeCount: p.nodes.length,
        );
        if (_activeProject?.id == p.id) {
          _activeProject = p;
          _setSingleSelectionInternal(p.rootNodeId);
        }
      }

      _index = _index.copyWith(projects: summaryMap.values.toList());
      await _storage.saveIndex(_index);
      _pendingSyncConflict = null;
      _githubSyncConfig = _githubSyncConfig.copyWith(
        lastSyncedAt: DateTime.now().toUtc(),
        lastSyncMessage: '已从 GitHub 拉取并同步 ${pulled.length} 个项目',
        remoteShas: Map<String, String>.unmodifiable(nextShas),
      );
      _scheduleAppearanceSave();
      return pulled.length;
    } finally {
      _isSyncingGitHub = false;
      _safeNotify();
    }
  }
}
