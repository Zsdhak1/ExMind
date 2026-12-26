part of 'mind_map_controller.dart';

/// 一键 GitHub 登录并自动建库绑定后的摘要结果。
class GitHubSetupSummary {
  const GitHubSetupSummary({
    required this.accountLogin,
    required this.repoFullName,
    required this.repoCreated,
    required this.initialSyncMessage,
  });

  final String accountLogin;
  final String repoFullName;
  final bool repoCreated;
  final String initialSyncMessage;
}

/// GitHub 私有库直连同步、OAuth 登录自动建库、防抖自动推送与 SHA 冲突解决扩展。
extension MindMapControllerGitHubSync on MindMapController {
  void updateGitHubSyncConfig(GitHubSyncConfig next) {
    _githubSyncConfig = next;
    _scheduleAppearanceSave();
    _safeNotify();
  }

  Future<String> testGitHubSyncConnection() {
    return _githubSyncService.testConnection(_githubSyncConfig);
  }

  Future<GitHubDeviceCode> requestGitHubDeviceCode(String clientId) {
    return _githubSyncService.requestDeviceCode(clientId);
  }

  Future<GitHubDevicePollResult> pollGitHubDeviceToken({
    required String clientId,
    required String deviceCode,
  }) {
    return _githubSyncService.pollDeviceAccessToken(
      clientId: clientId,
      deviceCode: deviceCode,
    );
  }

  /// 拿到 GitHub Token（来自 OAuth Device Flow、本机 gh CLI 或 PAT）后：
  /// 1) 自动读取当前账号信息；
  /// 2) 自动检查目标私有仓库，不存在时自动创建并初始化；
  /// 3) 自动保存配置并开启云端同步；
  /// 4) 若为新建库则立即推送当前项目，若为已有库则拉取云端项目（若云端为空则推送当前项目）。
  Future<GitHubSetupSummary> completeGitHubLoginAndSetupRepo({
    required String token,
    required String authMethod,
    String? oauthClientId,
    String preferredRepoName = GitHubSyncConfig.defaultRepoName,
    String? basePath,
  }) async {
    _isSyncingGitHub = true;
    _safeNotify();
    try {
      final account = await _githubSyncService.fetchAuthenticatedUser(token);
      final repoSetup = await _githubSyncService.ensureSyncRepository(
        token: token,
        owner: account.login,
        repoName: preferredRepoName,
      );

      _pendingSyncConflict = null;
      _githubSyncConfig = _githubSyncConfig.copyWith(
        enabled: true,
        owner: repoSetup.owner,
        repo: repoSetup.repo,
        branch: repoSetup.branch,
        basePath: (basePath ?? _githubSyncConfig.basePath).trim().isEmpty
            ? 'exmind-data'
            : (basePath ?? _githubSyncConfig.basePath).trim(),
        token: token.trim(),
        oauthClientId: oauthClientId?.trim().isNotEmpty == true
            ? oauthClientId!.trim()
            : _githubSyncConfig.oauthClientId,
        accountLogin: account.login,
        accountName: account.name,
        accountAvatarUrl: account.avatarUrl,
        authMethod: authMethod,
        lastSyncMessage: repoSetup.created
            ? '已自动创建私有仓库 ${repoSetup.fullName}，准备首次同步...'
            : '已连接到仓库 ${repoSetup.fullName}，正在同步...',
      );
      _scheduleAppearanceSave();
      _safeNotify();
    } finally {
      _isSyncingGitHub = false;
      _safeNotify();
    }

    final repoFullName = _githubSyncConfig.repoFullName;
    final repoCreated =
        _githubSyncConfig.lastSyncMessage?.contains('已自动创建私有仓库') ?? false;
    String syncMsg;

    if (repoCreated) {
      final pushRes = await pushActiveProjectToGitHub(forceOverwrite: false);
      syncMsg = pushRes.message;
    } else {
      final pulledCount = await pullProjectsFromGitHub();
      if (pulledCount > 0) {
        syncMsg = '已从 $repoFullName 拉取 $pulledCount 个云端项目';
      } else {
        final pushRes = await pushActiveProjectToGitHub(forceOverwrite: false);
        syncMsg = pushRes.message;
      }
    }

    return GitHubSetupSummary(
      accountLogin: _githubSyncConfig.displayAccountLogin,
      repoFullName: repoFullName,
      repoCreated: repoCreated,
      initialSyncMessage: syncMsg,
    );
  }

  /// 退出 GitHub 登录并停用云端同步（保留本地项目与已填写的 OAuth Client ID）。
  void signOutGitHubSync() {
    _autoSyncTimer?.cancel();
    _pendingSyncConflict = null;
    _githubSyncConfig = _githubSyncConfig.signOut();
    _scheduleAppearanceSave();
    _safeNotify();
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

  /// 后台为当前项目中尚未携带缩略图的存量图片/可预览文件节点自动生成并补齐小体积缩略图
  /// （仅桌面端生效，避免旧项目同步至网页端后缺少缩略图，不污染撤销栈）。
  Future<int> backfillMissingThumbnailsForActiveProject() async {
    if (!MediaPreviewService.instance.supportsLocalMedia) return 0;
    final initial = _activeProject;
    if (initial == null) return 0;

    final projectId = initial.id;
    final pending = <({
      String sheetId,
      String nodeId,
      String localPath,
      String fileName,
      String? mimeType,
    })>[];

    for (final sheet in initial.resolvedSheets) {
      for (final node in sheet.nodes.values) {
        final p = node.payload;
        if (p == null || p.hasThumbnail) continue;
        if (node.kind == NodeKind.image) {
          final path = p.effectiveImageLocalPath;
          if (path != null && path.isNotEmpty) {
            pending.add((
              sheetId: sheet.id,
              nodeId: node.id,
              localPath: path,
              fileName: node.title,
              mimeType: inferMimeFromName(path) ?? inferMimeFromName(node.title),
            ));
          }
        } else if (node.kind == NodeKind.file) {
          final ref = p.fileRef;
          final path = ref?.localPath?.trim();
          final fileName = ref?.name ?? node.title;
          if (path != null &&
              path.isNotEmpty &&
              describeFileType(fileName, ref?.mimeType).supportsInlinePreview) {
            pending.add((
              sheetId: sheet.id,
              nodeId: node.id,
              localPath: path,
              fileName: fileName,
              mimeType: ref?.mimeType ?? inferMimeFromName(fileName),
            ));
          }
        }
      }
    }

    if (pending.isEmpty) return 0;

    final generatedByKey = <String, CachedThumbnail>{};
    for (final task in pending) {
      if (_disposed || _activeProject?.id != projectId) return 0;
      final thumb = await ThumbnailService.instance.generateThumbnailForLocalPath(
        task.localPath,
        fileName: task.fileName,
        mimeType: task.mimeType,
      );
      if (thumb != null) {
        generatedByKey['${task.sheetId}|${task.nodeId}'] = thumb;
      }
    }

    if (generatedByKey.isEmpty || _disposed) return 0;
    final current = _activeProject;
    if (current == null || current.id != projectId) return 0;

    var patchedCount = 0;
    final nextSheets = <MindCanvasSheet>[];
    Map<String, MindNode>? updatedActiveNodes;

    for (final sheet in current.resolvedSheets) {
      Map<String, MindNode>? nextNodes;
      for (final entry in sheet.nodes.entries) {
        final thumb = generatedByKey['${sheet.id}|${entry.key}'];
        if (thumb == null) continue;
        final node = entry.value;
        final payload = node.payload;
        if (payload == null || payload.hasThumbnail) continue;
        nextNodes ??= Map<String, MindNode>.from(sheet.nodes);
        nextNodes[entry.key] = node.copyWith(
          payload: payload.copyWith(
            thumbnailBase64: thumb.base64Data,
            thumbnailMime: thumb.mimeType,
            thumbnailWidth: thumb.width,
            thumbnailHeight: thumb.height,
            thumbnailSourceKey: thumb.sourceKey,
            previewAspectRatio: payload.previewAspectRatio ??
                (thumb.height > 0 ? thumb.width / thumb.height : null),
          ),
        );
        patchedCount++;
      }
      if (nextNodes != null) {
        nextSheets.add(sheet.copyWith(nodes: nextNodes));
        if (sheet.id == current.activeSheetId) {
          updatedActiveNodes = nextNodes;
        }
      } else {
        nextSheets.add(sheet);
      }
    }

    if (patchedCount == 0) return 0;
    _activeProject = current.copyWith(
      nodes: updatedActiveNodes ?? current.nodes,
      sheets: nextSheets,
      updatedAt: DateTime.now().toUtc(),
    );
    _scheduleSave();
    _safeNotify();
    return patchedCount;
  }

  bool _projectsHaveContentDivergence(
    MindMapProject local,
    MindMapProject remote,
  ) {
    if (local.updatedAt != remote.updatedAt ||
        local.name != remote.name ||
        local.nodes.length != remote.nodes.length) {
      return true;
    }
    return jsonEncode(local.toJson()) != jsonEncode(remote.toJson());
  }

  /// 将当前活动项目推送到 GitHub（支持 SHA 冲突检测与强制覆盖）。
  Future<GitHubPushResult> pushActiveProjectToGitHub({
    bool forceOverwrite = false,
    bool silent = false,
  }) async {
    final initialProject = _activeProject;
    if (initialProject == null) {
      return const GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        message: '当前无活动项目',
      );
    }
    if (forceOverwrite &&
        _pendingSyncConflict?.projectId != null &&
        _pendingSyncConflict!.projectId != initialProject.id) {
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        projectId: initialProject.id,
        message: '当前存在其他项目的同步冲突，请先切换回冲突项目再强制覆盖',
      );
    }
    if (_isSyncingGitHub) {
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        projectId: initialProject.id,
        message: '正在同步中，请稍候',
      );
    }

    _isSyncingGitHub = true;
    _safeNotify();
    try {
      await backfillMissingThumbnailsForActiveProject();
      await flushSave(scheduleAutoSync: false);
      final project = _activeProject;
      if (project == null) {
        return const GitHubPushResult(
          outcome: GitHubPushOutcome.failed,
          message: '当前无活动项目',
        );
      }
      if (forceOverwrite &&
          _pendingSyncConflict?.projectId != null &&
          _pendingSyncConflict!.projectId != project.id) {
        return GitHubPushResult(
          outcome: GitHubPushOutcome.failed,
          projectId: project.id,
          message: '当前存在其他项目的同步冲突，请先切换回冲突项目再强制覆盖',
        );
      }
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
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        projectId: _activeProject?.id,
        message: msg,
      );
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

    if (_activeProject?.id != remoteProject.id && _hasDirtyChanges) {
      await flushSave();
    }

    final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
    if (conflict.remoteSha != null && conflict.remoteSha!.isNotEmpty) {
      nextShas[remoteProject.id] = conflict.remoteSha!;
    }
    _pendingSyncConflict = null;
    await _withProjectWriteLock(remoteProject.id, () async {
      await _storage.saveProject(remoteProject);
      _saveTimer?.cancel();
      _saveTimer = null;
      _hasDirtyChanges = false;
      _activeProject = remoteProject;
      _clearUndoAndSheetStacks();
      editingNodeId = null;
      editingReplaceInitialText = null;
      _drillDownRootId = null;
      _pendingAiReview = null;
      _updateIndexSummaryFor(remoteProject);
      await _saveIndexSerialized(_index);
      _setSingleSelectionInternal(remoteProject.rootNodeId);
    });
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
      await flushSave(scheduleAutoSync: false);
      final activeBeforeId = _activeProject?.id;
      final activeBeforeUpdatedAt = _activeProject?.updatedAt;
      final previousConflict = _pendingSyncConflict;
      final warnings = <String>[];
      final pulled = await _githubSyncService.pullAllProjects(
        _githubSyncConfig,
        onWarning: warnings.add,
      );
      final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
      final summaryMap = <String, ProjectSummary>{
        for (final s in _index.projects) s.id: s,
      };
      GitHubPushResult? nextPendingConflict;
      var backupCount = 0;

      for (final item in pulled) {
        final p = item.project;
        await _withProjectWriteLock(p.id, () async {
          final localProject = (_activeProject?.id == p.id)
              ? _activeProject
              : await _storage.loadProject(p.id);
          final activeEditedDuringPull = p.id == activeBeforeId &&
              _activeProject?.id == p.id &&
              (_activeProject?.updatedAt != activeBeforeUpdatedAt ||
                  _hasDirtyChanges);
          final hasUnresolvedConflict = previousConflict?.projectId == p.id;

          if (activeEditedDuringPull || hasUnresolvedConflict) {
            nextPendingConflict = GitHubPushResult(
              outcome: GitHubPushOutcome.conflict,
              projectId: p.id,
              message:
                  '拉取时检测到本地「${localProject?.name ?? p.name}」有未同步改动或未解决冲突，已保留本地版本',
              remoteSha: item.remoteSha.isEmpty ? null : item.remoteSha,
              remoteProject: p,
            );
            return;
          }

          final hasKnownSha = _githubSyncConfig.remoteShas.containsKey(p.id);
          if (localProject != null &&
              !hasKnownSha &&
              _projectsHaveContentDivergence(localProject, p)) {
            final backupId =
                'proj_${MindMapController._uuid.v4().substring(0, 8)}';
            final backupName = '${localProject.name}（本地备份）';
            final backup =
                MindMapProject.fromJson(localProject.toJson()).copyWith(
              id: backupId,
              name: backupName,
            );
            await _storage.saveProject(backup);
            summaryMap[backupId] = ProjectSummary(
              id: backupId,
              name: backupName,
              updatedAt: backup.updatedAt,
              nodeCount: backup.nodes.length,
            );
            _projectPreviewCache[backupId] = (
              updatedAt: backup.updatedAt,
              project: backup,
            );
            backupCount++;
          }

          await _storage.saveProject(p);
          if (item.remoteSha.isNotEmpty) {
            nextShas[p.id] = item.remoteSha;
          }
          final prev = summaryMap[p.id];
          summaryMap[p.id] = ProjectSummary(
            id: p.id,
            name: p.name,
            updatedAt: p.updatedAt,
            nodeCount: p.nodes.length,
            isStarred: prev?.isStarred ?? false,
            trashedAt: prev?.trashedAt,
          );
          _projectPreviewCache[p.id] = (updatedAt: p.updatedAt, project: p);
          if (_activeProject?.id == p.id) {
            _saveTimer?.cancel();
            _saveTimer = null;
            _hasDirtyChanges = false;
            _activeProject = p;
            _clearUndoAndSheetStacks();
            editingNodeId = null;
            editingReplaceInitialText = null;
            _drillDownRootId = null;
            _pendingAiReview = null;
            _setSingleSelectionInternal(p.rootNodeId);
          }
        });
      }

      if (nextPendingConflict == null &&
          previousConflict?.projectId != null &&
          !pulled.any((item) => item.project.id == previousConflict!.projectId)) {
        nextPendingConflict = previousConflict;
      }

      _index = _index.copyWith(projects: summaryMap.values.toList());
      await _saveIndexSerialized(_index);
      _pendingSyncConflict = nextPendingConflict;

      final details = <String>[];
      if (backupCount > 0) details.add('已备份 $backupCount 个本地冲突项目');
      if (nextPendingConflict != null) details.add('保留 1 个待处理冲突');
      if (warnings.isNotEmpty) details.add('跳过 ${warnings.length} 个异常文件');
      final suffix = details.isEmpty ? '' : '（${details.join('，')}）';
      _githubSyncConfig = _githubSyncConfig.copyWith(
        lastSyncedAt: DateTime.now().toUtc(),
        lastSyncMessage: '已从 GitHub 拉取并同步 ${pulled.length} 个项目$suffix',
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
