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

/// 在线文件节点标记/上传操作结果。
class OnlineFileActionResult {
  const OnlineFileActionResult({
    required this.ok,
    required this.message,
    this.onlineUrl,
  });

  final bool ok;
  final String message;
  final String? onlineUrl;
}

/// 冲突按节点选择性合并的执行结果。
class SelectiveConflictMergeResult {
  const SelectiveConflictMergeResult({
    required this.applied,
    required this.message,
    this.mergeResult,
    this.pushResult,
  });

  final bool applied;
  final String message;
  final SelectiveMergeResult? mergeResult;
  final GitHubPushResult? pushResult;
}

/// GitHub 私有库直连同步、OAuth 登录自动建库、防抖自动推送与 SHA 冲突解决扩展。
extension MindMapControllerGitHubSync on MindMapController {
  void updateGitHubSyncConfig(GitHubSyncConfig next) {
    if (next.token.trim() != _githubSyncConfig.token.trim()) {
      _githubSecretDirtyInSession = true;
    }
    _githubSyncConfig = next;
    if (!next.enabled || !next.autoPushOnSave) {
      _autoSyncTimer?.cancel();
      _autoSyncTimer = null;
    }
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
    _setSyncingGitHub(true);
    try {
      final account = await _githubSyncService.fetchAuthenticatedUser(token);
      final repoSetup = await _githubSyncService.ensureSyncRepository(
        token: token,
        owner: account.login,
        repoName: preferredRepoName,
      );

      _pendingSyncConflict = null;
      _githubSecretDirtyInSession = true;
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
      _setSyncingGitHub(false);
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
    _githubSecretDirtyInSession = true;
    _githubSyncConfig = _githubSyncConfig.signOut();
    _scheduleAppearanceSave();
    _safeNotify();
  }

  void _recordSyncAudit({
    required SyncAuditAction action,
    required String summary,
    String? projectId,
    String? projectName,
    String? detail,
    String? localShaBefore,
    String? remoteSha,
    String? diffSummary,
  }) {
    final entry = SyncAuditEntry(
      id: 'sync_${MindMapController._uuid.v4().substring(0, 8)}',
      timestamp: DateTime.now(),
      action: action,
      projectId: projectId,
      projectName: projectName,
      summary: summary,
      detail: detail,
      localShaBefore: localShaBefore,
      remoteSha: remoteSha,
      diffSummary: diffSummary,
    );
    final next = <SyncAuditEntry>[entry, ..._syncAuditLog];
    _syncAuditLog = List<SyncAuditEntry>.unmodifiable(
      next.length > MindMapController._maxSyncAuditEntries
          ? next.sublist(0, MindMapController._maxSyncAuditEntries)
          : next,
    );
  }

  /// 同步元数据（SHA、基准哈希、审计日志）发生变更后立即落盘，避免 260ms 防抖在快速退出时丢失。
  Future<void> _persistSyncStateImmediately() async {
    _appearanceSaveTimer?.cancel();
    _appearanceSaveTimer = null;
    await _saveAppearancePrefs();
  }

  void clearSyncAuditLog() {
    if (_syncAuditLog.isEmpty) return;
    _syncAuditLog = const <SyncAuditEntry>[];
    unawaited(_persistSyncStateImmediately());
    _safeNotify();
  }

  /// 生成不含 Token / API Key 的同步诊断摘要文本，便于排查冲突。
  String buildSyncAuditDiagnosticText() {
    final gh = _githubSyncConfig;
    final active = _activeProject;
    final conflict = _pendingSyncConflict;
    final buf = StringBuffer()
      ..writeln('=== ExMind 云端同步诊断摘要 ===')
      ..writeln('仓库: ${gh.isConfigured ? gh.repoFullName : '未配置'} (${gh.branch})')
      ..writeln('启用同步: ${gh.enabled ? '是' : '否'} · 自动推送: ${gh.autoPushOnSave ? '开启' : '关闭'} · 自动拉取: ${gh.autoPullOnLaunch ? '开启' : '关闭'}')
      ..writeln('上次同步: ${gh.lastSyncedAt?.toLocal().toIso8601String() ?? '无'}')
      ..writeln('当前项目: ${active?.name ?? '无'} (${active?.id ?? '-'})');
    if (active != null) {
      buf.writeln(
        '当前基准 SHA: ${SyncAuditEntry.shortSha(gh.remoteShas[active.id])}',
      );
    }
    if (conflict != null) {
      buf
        ..writeln('待处理冲突: ${conflict.conflictCause ?? conflict.message}')
        ..writeln(
          '冲突 SHA: ${SyncAuditEntry.shortSha(conflict.knownRemoteSha)} -> ${SyncAuditEntry.shortSha(conflict.remoteSha)}',
        );
    } else {
      buf.writeln('待处理冲突: 无');
    }
    buf.writeln('--- 最近审计记录 ---');
    for (final entry in _syncAuditLog.take(30)) {
      final ts = entry.timestamp.toLocal().toIso8601String().replaceFirst('T', ' ').split('.').first;
      buf.writeln(
        '[$ts] [${entry.actionLabel}] ${entry.projectName ?? entry.projectId ?? '-'}：${entry.summary}'
        '${entry.diffSummary == null ? '' : '（${entry.diffSummary}）'}',
      );
    }
    return buf.toString().trimRight();
  }

  Future<void> _runStartupGitHubSyncAndBackfill() async {
    if (_disposed) return;
    if (_githubSyncConfig.enabled &&
        _githubSyncConfig.isConfigured &&
        _githubSyncConfig.autoPullOnLaunch) {
      await syncActiveProjectFromGitHubIfClean(silent: true);
    }
    if (!_disposed && MediaPreviewService.instance.supportsLocalMedia) {
      await backfillMissingThumbnailsForActiveProject(scheduleAutoSync: false);
    }
  }

  Future<void> _runProjectSwitchSyncAndBackfill() async {
    if (_disposed) return;
    if (_githubSyncConfig.enabled &&
        _githubSyncConfig.isConfigured &&
        _githubSyncConfig.autoPullOnLaunch) {
      await syncActiveProjectFromGitHubIfClean(silent: true);
    }
    if (!_disposed && MediaPreviewService.instance.supportsLocalMedia) {
      await backfillMissingThumbnailsForActiveProject(scheduleAutoSync: false);
    }
  }

  /// App 切回前台时轻量检测云端更新（20 秒节流，避免频繁请求）。
  Future<bool> handleAppResumedForSync() async {
    if (_disposed ||
        !_githubSyncConfig.enabled ||
        !_githubSyncConfig.isConfigured ||
        !_githubSyncConfig.autoPullOnLaunch) {
      return false;
    }
    final now = DateTime.now();
    final last = _lastAutoResumePullAt;
    if (last != null && now.difference(last) < const Duration(seconds: 20)) {
      return false;
    }
    _lastAutoResumePullAt = now;
    return syncActiveProjectFromGitHubIfClean(silent: true);
  }

  /// 退出或切后台前冲刷挂起的 6 秒自动同步推送，避免刚编辑完切换设备造成漏推。
  Future<void> flushPendingGitHubSync({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (_disposed ||
        !_githubSyncConfig.enabled ||
        !_githubSyncConfig.isConfigured ||
        _hasPendingSyncConflict ||
        isViewingSharedProject) {
      return;
    }
    final inFlight = _inFlightCloudPush;
    if (inFlight != null) {
      try {
        await inFlight.timeout(timeout);
      } catch (_) {}
      return;
    }
    if (_autoSyncTimer?.isActive ?? false) {
      _autoSyncTimer?.cancel();
      _autoSyncTimer = null;
      try {
        await pushActiveProjectToGitHub(silent: true).timeout(timeout);
      } catch (_) {}
    }
  }

  /// 启动 / 切回前台 / 切换项目时单文件轻量同步检测：
  /// - 语义内容一致时静默校准 `remoteShas` 与 `syncedContentHashes`；
  /// - 本地干净且远端更新时无感快进拉取；
  /// - 双向都有实质改动时才触发冲突并写入审计日志。
  Future<bool> syncActiveProjectFromGitHubIfClean({bool silent = true}) async {
    if (_disposed ||
        !_githubSyncConfig.enabled ||
        !_githubSyncConfig.isConfigured ||
        _isSyncingGitHub ||
        _hasPendingSyncConflict ||
        isViewingSharedProject) {
      return false;
    }
    final initial = _activeProject;
    if (initial == null) return false;
    final projectId = initial.id;
    final knownSha = _githubSyncConfig.remoteShas[projectId];
    final knownHash = _githubSyncConfig.syncedContentHashes[projectId];
    final wasDirtyAtStart = _hasDirtyChanges;

    _setSyncingGitHub(true);
    try {
      final remote = await _githubSyncService.fetchRemoteProjectSnapshot(
        _githubSyncConfig,
        projectId,
        knownRemoteSha: knownSha,
      );
      if (_disposed || _activeProject?.id != projectId) return false;
      if (remote.notModified) {
        if (knownHash == null || knownHash.isEmpty) {
          final nextHashes =
              Map<String, String>.from(_githubSyncConfig.syncedContentHashes)
                ..[projectId] = computeProjectSemanticHash(initial);
          _githubSyncConfig = _githubSyncConfig.copyWith(
            syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
          );
          await _persistSyncStateImmediately();
        }
        return false;
      }
      if (remote.statusCode != 200 ||
          remote.sha == null ||
          remote.sha!.isEmpty ||
          remote.project == null) {
        return false;
      }
      final remoteSha = remote.sha!;
      final remoteProject = remote.project!;

      if (remoteSha == knownSha) {
        if (knownHash == null || knownHash.isEmpty) {
          final nextHashes =
              Map<String, String>.from(_githubSyncConfig.syncedContentHashes)
                ..[projectId] = computeProjectSemanticHash(initial);
          _githubSyncConfig = _githubSyncConfig.copyWith(
            syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
          );
          await _persistSyncStateImmediately();
        }
        return false;
      }

      // 请求期间若用户继续编辑了本地内容，则绝不覆盖本地，改按冲突处理
      final current = _activeProject;
      if (current == null || current.id != projectId) return false;
      final remoteHash = computeProjectSemanticHash(remoteProject);
      final currentLocalHash = computeProjectSemanticHash(current);

      if (currentLocalHash == remoteHash) {
        final hadRemoteSha =
            _githubSyncConfig.remoteShas.containsKey(projectId);
        final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas)
          ..[projectId] = remoteSha;
        final nextHashes =
            Map<String, String>.from(_githubSyncConfig.syncedContentHashes)
              ..[projectId] = remoteHash;
        _githubSyncConfig = _githubSyncConfig.copyWith(
          lastSyncedAt: DateTime.now().toUtc(),
          lastSyncMessage: '云端与本地内容一致，已校准同步版本号',
          remoteShas: Map<String, String>.unmodifiable(nextShas),
          syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
        );
        _recordSyncAudit(
          action: SyncAuditAction.shaReconciled,
          projectId: projectId,
          projectName: current.name,
          summary: '本地与云端内容完全一致，已自动校准版本号',
          localShaBefore: knownSha,
          remoteSha: remoteSha,
        );
        await _persistSyncStateImmediately();
        if (!hadRemoteSha) {
          _safeNotify();
        }
        return false;
      }

      final editedDuringFetch = !identical(current, initial) &&
          currentLocalHash != computeProjectSemanticHash(initial);
      final localIsClean = !wasDirtyAtStart &&
          !_hasDirtyChanges &&
          !editedDuringFetch &&
          knownHash != null &&
          knownHash.isNotEmpty &&
          currentLocalHash == knownHash;

      if (localIsClean) {
        final prevSelectedId = selectedNodeId;
        await _withProjectWriteLock(projectId, () async {
          await _snapshotQuietly(current, incoming: remoteProject);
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
          await _saveIndexSerialized();
          _projectPreviewCache.put(projectId, (
            updatedAt: remoteProject.updatedAt,
            project: remoteProject,
          ));
          _nonActiveDeliverablesCache.remove(projectId);
          GlobalSearchService.invalidateProjectCache(this, projectId);
          _bumpProjectRevision(projectId);
          _setSingleSelectionInternal(
            (prevSelectedId != null &&
                    remoteProject.nodes.containsKey(prevSelectedId))
                ? prevSelectedId
                : remoteProject.rootNodeId,
          );
        });
        final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas)
          ..[projectId] = remoteSha;
        final nextHashes =
            Map<String, String>.from(_githubSyncConfig.syncedContentHashes)
              ..[projectId] = remoteHash;
        final diff = computeSyncProjectDiff(current, remoteProject);
        _githubSyncConfig = _githubSyncConfig.copyWith(
          lastSyncedAt: DateTime.now().toUtc(),
          lastSyncMessage: '已自动同步云端最新版本「${remoteProject.name}」',
          remoteShas: Map<String, String>.unmodifiable(nextShas),
          syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
        );
        _recordSyncAudit(
          action: SyncAuditAction.autoPullFastForward,
          projectId: projectId,
          projectName: remoteProject.name,
          summary: '检测到云端有新版本且本地无未推送改动，已自动快进更新',
          localShaBefore: knownSha,
          remoteSha: remoteSha,
          diffSummary: diff.humanSummary,
        );
        await _persistSyncStateImmediately();
        _safeNotify();
        return true;
      }

      // 双向存在实质分歧：挂起冲突并记录差异摘要
      final diff = computeSyncProjectDiff(current, remoteProject);
      const cause = '启动/切回时发现本地与云端均有未合并修改';
      _pendingSyncConflict = GitHubPushResult(
        outcome: GitHubPushOutcome.conflict,
        projectId: projectId,
        message: '发现云端与本地均存在未合并改动（${diff.humanSummary}）',
        remoteSha: remoteSha,
        knownRemoteSha: knownSha,
        remoteProject: remoteProject,
        conflictCause: cause,
      );
      _githubSyncConfig = _githubSyncConfig.copyWith(
        lastSyncMessage: _pendingSyncConflict!.message,
      );
      _recordSyncAudit(
        action: SyncAuditAction.conflictDetected,
        projectId: projectId,
        projectName: current.name,
        summary: cause,
        localShaBefore: knownSha,
        remoteSha: remoteSha,
        diffSummary: diff.humanSummary,
      );
      await _persistSyncStateImmediately();
      _safeNotify();
      return false;
    } catch (e) {
      if (!silent) {
        _recordSyncAudit(
          action: SyncAuditAction.pullFailed,
          projectId: projectId,
          projectName: initial.name,
          summary: '自动检查云端更新失败',
          detail: '$e',
          localShaBefore: knownSha,
        );
        await _persistSyncStateImmediately();
      }
      return false;
    } finally {
      _setSyncingGitHub(false);
    }
  }

  void _scheduleAutoGitHubSync() {
    if (!_githubSyncConfig.enabled ||
        !_githubSyncConfig.autoPushOnSave ||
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
  Future<int> backfillMissingThumbnailsForActiveProject({
    bool scheduleAutoSync = false,
  }) async {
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
    _scheduleSave(scheduleAutoSync: scheduleAutoSync);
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

    _setSyncingGitHub(true);
    final opFuture = _executePushActiveProject(
      forceOverwrite: forceOverwrite,
      silent: silent,
    );
    _inFlightCloudPush = opFuture;
    try {
      return await opFuture;
    } finally {
      if (identical(_inFlightCloudPush, opFuture)) {
        _inFlightCloudPush = null;
      }
      _setSyncingGitHub(false);
    }
  }

  Future<GitHubPushResult> _executePushActiveProject({
    required bool forceOverwrite,
    required bool silent,
  }) async {
    final initialProject = _activeProject;
    if (initialProject == null) {
      return const GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        message: '当前无活动项目',
      );
    }
    try {
      await backfillMissingThumbnailsForActiveProject(scheduleAutoSync: false);
      await uploadPendingOnlineFilesToGitHub();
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

      final prevConflict = _pendingSyncConflict;
      if (res.outcome == GitHubPushOutcome.synced) {
        final hadRemoteSha =
            _githubSyncConfig.remoteShas.containsKey(project.id);
        final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
        if (res.remoteSha != null && res.remoteSha!.isNotEmpty) {
          nextShas[project.id] = res.remoteSha!;
        }
        final remoteShaKeyAdded =
            !hadRemoteSha && nextShas.containsKey(project.id);
        final nextHashes =
            Map<String, String>.from(_githubSyncConfig.syncedContentHashes)
              ..[project.id] = computeProjectSemanticHash(project);
        if (_pendingSyncConflict?.projectId == project.id) {
          _pendingSyncConflict = null;
        }
        _githubSyncConfig = _githubSyncConfig.copyWith(
          lastSyncedAt: DateTime.now().toUtc(),
          lastSyncMessage: res.message,
          remoteShas: Map<String, String>.unmodifiable(nextShas),
          syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
        );
        _recordSyncAudit(
          action: res.shaReconciled
              ? SyncAuditAction.shaReconciled
              : (forceOverwrite
                  ? SyncAuditAction.forcePush
                  : (silent
                      ? SyncAuditAction.autoPush
                      : SyncAuditAction.manualPush)),
          projectId: project.id,
          projectName: project.name,
          summary: res.message,
          localShaBefore: knownSha,
          remoteSha: res.remoteSha,
        );
        await _persistSyncStateImmediately();
        if (prevConflict != _pendingSyncConflict || remoteShaKeyAdded) {
          _safeNotify();
        }
      } else if (res.outcome == GitHubPushOutcome.conflict) {
        final diffSummary = res.remoteProject != null
            ? computeSyncProjectDiff(project, res.remoteProject!).humanSummary
            : null;
        _pendingSyncConflict = res;
        _githubSyncConfig = _githubSyncConfig.copyWith(
          lastSyncMessage: res.message,
        );
        _recordSyncAudit(
          action: SyncAuditAction.conflictDetected,
          projectId: project.id,
          projectName: project.name,
          summary: res.conflictCause ?? '远端 SHA 不一致',
          detail: res.message,
          localShaBefore: knownSha,
          remoteSha: res.remoteSha,
          diffSummary: diffSummary,
        );
        await _persistSyncStateImmediately();
        _safeNotify();
      } else {
        if (!silent) {
          _githubSyncConfig = _githubSyncConfig.copyWith(
            lastSyncMessage: res.message,
          );
        }
        _recordSyncAudit(
          action: SyncAuditAction.pushFailed,
          projectId: project.id,
          projectName: project.name,
          summary: res.message,
          localShaBefore: knownSha,
        );
        await _persistSyncStateImmediately();
      }
      return res;
    } catch (e) {
      final msg = '同步异常：$e';
      if (!silent) {
        _githubSyncConfig = _githubSyncConfig.copyWith(lastSyncMessage: msg);
      }
      _recordSyncAudit(
        action: SyncAuditAction.pushFailed,
        projectId: _activeProject?.id,
        projectName: _activeProject?.name,
        summary: msg,
        localShaBefore: _activeProject != null
            ? _githubSyncConfig.remoteShas[_activeProject!.id]
            : null,
      );
      await _persistSyncStateImmediately();
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        projectId: _activeProject?.id,
        message: msg,
      );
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
    final nextHashes =
        Map<String, String>.from(_githubSyncConfig.syncedContentHashes)
          ..[remoteProject.id] = computeProjectSemanticHash(remoteProject);
    final diffSummary = _activeProject != null &&
            _activeProject!.id == remoteProject.id
        ? computeSyncProjectDiff(_activeProject!, remoteProject).humanSummary
        : null;
    _pendingSyncConflict = null;
    await _withProjectWriteLock(remoteProject.id, () async {
      await _snapshotQuietly(await loadProjectSnapshot(remoteProject.id), incoming: remoteProject);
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
      await _saveIndexSerialized();
      _projectPreviewCache.put(remoteProject.id, (
        updatedAt: remoteProject.updatedAt,
        project: remoteProject,
      ));
      _nonActiveDeliverablesCache.remove(remoteProject.id);
      GlobalSearchService.invalidateProjectCache(this, remoteProject.id);
      _bumpProjectRevision(remoteProject.id);
      _setSingleSelectionInternal(remoteProject.rootNodeId);
    });
    _githubSyncConfig = _githubSyncConfig.copyWith(
      lastSyncedAt: DateTime.now().toUtc(),
      lastSyncMessage: '已以云端版本更新「${remoteProject.name}」',
      remoteShas: Map<String, String>.unmodifiable(nextShas),
      syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
    );
    _recordSyncAudit(
      action: SyncAuditAction.conflictResolvedRemote,
      projectId: remoteProject.id,
      projectName: remoteProject.name,
      summary: '冲突处理：已采用云端最新版本覆盖本地',
      localShaBefore: conflict.knownRemoteSha,
      remoteSha: conflict.remoteSha,
      diffSummary: diffSummary,
    );
    await _persistSyncStateImmediately();
    _safeNotify();
    return true;
  }

  /// 冲突解决：保留两份——将当前本地版本另存为新项目副本，同时原项目更新为云端最新版本。
  Future<String?> resolveConflictKeepBoth() async {
    final conflict = _pendingSyncConflict;
    final remoteProject = conflict?.remoteProject;
    final localProject = _activeProject;
    if (conflict == null ||
        remoteProject == null ||
        localProject == null ||
        localProject.id != remoteProject.id) {
      return null;
    }

    final nowLocal = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${two(nowLocal.month)}-${two(nowLocal.day)} ${two(nowLocal.hour)}:${two(nowLocal.minute)}';
    final backupId = 'proj_${MindMapController._uuid.v4().substring(0, 8)}';
    final backupName = '${localProject.name}（本地冲突副本 $stamp）';
    final backupProject = MindMapProject.fromJson(localProject.toJson()).copyWith(
      id: backupId,
      name: backupName,
    );
    final diffSummary =
        computeSyncProjectDiff(localProject, remoteProject).humanSummary;

    await _withProjectWriteLock(backupId, () async {
      await _storage.saveProject(backupProject);
    });
    _projectPreviewCache.put(backupId, (
      updatedAt: backupProject.updatedAt,
      project: backupProject,
    ));

    final updatedProjects = <ProjectSummary>[
      ..._index.projects.where((p) => p.id != backupId),
      ProjectSummary(
        id: backupId,
        name: backupName,
        updatedAt: backupProject.updatedAt,
        nodeCount: backupProject.nodes.length,
      ),
    ];
    _index = _index.copyWith(projects: updatedProjects);

    final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
    if (conflict.remoteSha != null && conflict.remoteSha!.isNotEmpty) {
      nextShas[remoteProject.id] = conflict.remoteSha!;
    }
    final nextHashes =
        Map<String, String>.from(_githubSyncConfig.syncedContentHashes)
          ..[remoteProject.id] = computeProjectSemanticHash(remoteProject);
    _pendingSyncConflict = null;

    await _withProjectWriteLock(remoteProject.id, () async {
      await _snapshotQuietly(localProject, incoming: remoteProject);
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
      await _saveIndexSerialized();
      _projectPreviewCache.put(remoteProject.id, (
        updatedAt: remoteProject.updatedAt,
        project: remoteProject,
      ));
      _nonActiveDeliverablesCache.remove(remoteProject.id);
      GlobalSearchService.invalidateProjectCache(this, remoteProject.id);
      _bumpProjectRevision(remoteProject.id);
      _setSingleSelectionInternal(remoteProject.rootNodeId);
    });

    _githubSyncConfig = _githubSyncConfig.copyWith(
      lastSyncedAt: DateTime.now().toUtc(),
      lastSyncMessage: '已保留本地副本「$backupName」，并更新原项目为云端版本',
      remoteShas: Map<String, String>.unmodifiable(nextShas),
      syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
    );
    _recordSyncAudit(
      action: SyncAuditAction.conflictResolvedKeepBoth,
      projectId: remoteProject.id,
      projectName: remoteProject.name,
      summary: '冲突处理：已另存本地副本「$backupName」并更新为云端版本',
      localShaBefore: conflict.knownRemoteSha,
      remoteSha: conflict.remoteSha,
      diffSummary: diffSummary,
    );
    await _persistSyncStateImmediately();
    _safeNotify();
    return backupName;
  }

  /// 冲突解决：按节点/分支/画布选择性合并本地与云端版本。
  ///
  /// 合并前自动留存安全快照，通过 `_commitMutation` 提交变更以保留撤销栈，
  /// 记录 `conflictResolvedSelectiveMerge` 审计条目，并按需推送合并结果至云端。
  Future<SelectiveConflictMergeResult> resolveConflictSelectively(
    SelectiveMergeSelection selection, {
    bool pushAfterMerge = true,
  }) async {
    final conflict = _pendingSyncConflict;
    final remoteProject = conflict?.remoteProject;
    final localProject = _activeProject;
    if (conflict == null ||
        remoteProject == null ||
        localProject == null ||
        localProject.id != remoteProject.id) {
      return const SelectiveConflictMergeResult(
        applied: false,
        message: '当前冲突缺少云端快照，无法执行按节点合并',
      );
    }

    final diffSummary =
        computeSyncProjectDiff(localProject, remoteProject).humanSummary;
    final mergeResult = SelectiveDiffMergeEngine.merge(
      base: localProject,
      incoming: remoteProject,
      selection: selection,
    );

    final applied = await _withProjectWriteLock(localProject.id, () async {
      if (!identical(_activeProject, localProject)) return false;
      final backup = await recordProjectSnapshot(
        localProject,
        reason: '冲突合并前兜底',
        skipIfSameHash: false,
      );
      if (backup == null) return false;

      final merged = mergeResult.project.copyWith(
        updatedAt: DateTime.now().toUtc(),
      );
      editingNodeId = null;
      editingReplaceInitialText = null;
      _pendingAiReview = null;
      if (_drillDownRootId != null &&
          !merged.nodes.containsKey(_drillDownRootId)) {
        _drillDownRootId = null;
      }
      final nextSelected = selectedNodeId != null &&
              merged.nodes.containsKey(selectedNodeId)
          ? selectedNodeId!
          : merged.rootNodeId;
      _setSingleSelectionInternal(nextSelected);
      _commitMutation(merged);
      await flushSave(scheduleAutoSync: false);
      return !_hasDirtyChanges;
    });

    if (!applied) {
      return const SelectiveConflictMergeResult(
        applied: false,
        message: '保存合并结果或安全快照失败，请稍后重试',
      );
    }

    final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
    if (conflict.remoteSha != null && conflict.remoteSha!.isNotEmpty) {
      nextShas[localProject.id] = conflict.remoteSha!;
    }
    _pendingSyncConflict = null;

    final repairNote = mergeResult.hasRepairs ? '（${mergeResult.repairSummary}）' : '';
    final summaryText =
        '冲突处理：已按节点合并（本地 ${mergeResult.keptBaseNodeCount} · 云端 ${mergeResult.adoptedIncomingNodeCount}）$repairNote';

    _githubSyncConfig = _githubSyncConfig.copyWith(
      lastSyncMessage: summaryText,
      remoteShas: Map<String, String>.unmodifiable(nextShas),
    );
    _recordSyncAudit(
      action: SyncAuditAction.conflictResolvedSelectiveMerge,
      projectId: localProject.id,
      projectName: mergeResult.project.name,
      summary: summaryText,
      detail: mergeResult.hasRepairs ? mergeResult.repairSummary : null,
      localShaBefore: conflict.knownRemoteSha,
      remoteSha: conflict.remoteSha,
      diffSummary: diffSummary,
    );
    await _persistSyncStateImmediately();
    _safeNotify();

    GitHubPushResult? pushResult;
    if (pushAfterMerge && _githubSyncConfig.isConfigured) {
      pushResult = await pushActiveProjectToGitHub(silent: false);
    }

    final message = switch (pushResult?.outcome) {
      GitHubPushOutcome.synced =>
        '已按节点合并并同步至云端$repairNote',
      GitHubPushOutcome.conflict =>
        '已应用本地合并结果，但远端又有新变更，请再次核对同步$repairNote',
      GitHubPushOutcome.failed =>
        '已应用本地合并结果（可随时撤销），云端推送待重试：${pushResult!.message}$repairNote',
      _ => '已应用本地按节点合并结果（支持 Ctrl+Z 撤销）$repairNote',
    };

    return SelectiveConflictMergeResult(
      applied: true,
      mergeResult: mergeResult,
      pushResult: pushResult,
      message: message,
    );
  }

  /// 从 GitHub 私有库拉取全部云端项目并合并入本地工作空间。
  ///
  /// 默认启用增量 SHA 过滤（仅下载远端 SHA 变更或本地缺失的项目，避免静默覆盖本地改动）；
  /// 将 [forceFullPull] 设为 `true` 时会跳过 SHA 过滤并强制全量下载云端项目（覆盖前仍会自动留存快照）。
  Future<int> pullProjectsFromGitHub({bool forceFullPull = false}) async {
    if (_isSyncingGitHub) return 0;
    _setSyncingGitHub(true);
    try {
      await flushSave(scheduleAutoSync: false);
      final activeBeforeId = _activeProject?.id;
      final activeBeforeUpdatedAt = _activeProject?.updatedAt;
      final previousConflict = _pendingSyncConflict;
      final knownRemoteShas = <String, String>{};
      if (!forceFullPull) {
        final indexProjectIds = _index.projects.map((s) => s.id).toSet();
        final uncachedCandidates = <({String id, String sha})>[];
        for (final entry in _githubSyncConfig.remoteShas.entries) {
          final projectId = entry.key;
          final sha = entry.value.trim();
          if (sha.isEmpty || !indexProjectIds.contains(projectId)) continue;
          if (_activeProject?.id == projectId) {
            knownRemoteShas[projectId] = sha;
            continue;
          }
          uncachedCandidates.add((id: projectId, sha: sha));
        }
        const existenceBatchSize = 8;
        for (var i = 0; i < uncachedCandidates.length; i += existenceBatchSize) {
          final slice = uncachedCandidates
              .skip(i)
              .take(existenceBatchSize)
              .toList(growable: false);
          final existsFlags = await Future.wait(
            slice.map((c) => _storage.hasLocalProject(c.id)),
          );
          for (var j = 0; j < slice.length; j++) {
            if (existsFlags[j]) {
              knownRemoteShas[slice[j].id] = slice[j].sha;
            }
          }
        }
      }

      final warnings = <String>[];
      final skippedProjectIds = <String>[];
      final pulled = await _githubSyncService.pullAllProjects(
        _githubSyncConfig,
        knownRemoteShas: knownRemoteShas,
        onSkippedUnchanged: skippedProjectIds.add,
        onWarning: warnings.add,
      );
      final nextShas = Map<String, String>.from(_githubSyncConfig.remoteShas);
      final nextHashes =
          Map<String, String>.from(_githubSyncConfig.syncedContentHashes);
      final updatedSummaries = <String, ProjectSummary>{};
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
          final hasUnresolvedConflict =
              !forceFullPull && previousConflict?.projectId == p.id;

          if (activeEditedDuringPull || hasUnresolvedConflict) {
            nextPendingConflict = GitHubPushResult(
              outcome: GitHubPushOutcome.conflict,
              projectId: p.id,
              message:
                  '拉取时检测到本地「${localProject?.name ?? p.name}」有未同步改动或未解决冲突，已保留本地版本',
              remoteSha: item.remoteSha.isEmpty ? null : item.remoteSha,
              knownRemoteSha: _githubSyncConfig.remoteShas[p.id],
              remoteProject: p,
            );
            return;
          }

          final hasKnownSha = _githubSyncConfig.remoteShas.containsKey(p.id);
          final baselineHash = _githubSyncConfig.syncedContentHashes[p.id];
          final localModified = !forceFullPull &&
              localProject != null &&
              baselineHash != null &&
              baselineHash.isNotEmpty &&
              (identical(localProject, _activeProject)
                      ? _semanticHashOf(localProject)
                      : computeProjectSemanticHash(localProject)) !=
                  baselineHash;
          final needDivergenceCheck =
              localProject != null && (!hasKnownSha || localModified);
          final hasDivergence = needDivergenceCheck &&
              _projectsHaveContentDivergence(localProject, p);

          if (localModified && hasDivergence && p.id == _activeProject?.id) {
            nextPendingConflict = GitHubPushResult(
              outcome: GitHubPushOutcome.conflict,
              projectId: p.id,
              message:
                  '拉取时检测到本地「${localProject.name}」有未同步改动且云端也已更新，已保留本地版本',
              remoteSha: item.remoteSha.isEmpty ? null : item.remoteSha,
              knownRemoteSha: _githubSyncConfig.remoteShas[p.id],
              remoteProject: p,
            );
            return;
          }

          if (hasDivergence && (!hasKnownSha || localModified)) {
            final backupId =
                'proj_${MindMapController._uuid.v4().substring(0, 8)}';
            final backupName = '${localProject.name}（本地备份）';
            final backup =
                MindMapProject.fromJson(localProject.toJson()).copyWith(
              id: backupId,
              name: backupName,
            );
            await _storage.saveProject(backup);
            updatedSummaries[backupId] = ProjectSummary(
              id: backupId,
              name: backupName,
              updatedAt: backup.updatedAt,
              nodeCount: backup.nodes.length,
            );
            _projectPreviewCache.put(backupId, (
              updatedAt: backup.updatedAt,
              project: backup,
            ));
            backupCount++;
          }

          await _snapshotQuietly(localProject, incoming: p);
          await _storage.saveProject(p);
          if (item.remoteSha.isNotEmpty) {
            nextShas[p.id] = item.remoteSha;
          }
          nextHashes[p.id] = computeProjectSemanticHash(p);
          updatedSummaries[p.id] = ProjectSummary(
            id: p.id,
            name: p.name,
            updatedAt: p.updatedAt,
            nodeCount: p.nodes.length,
          );
          _projectPreviewCache.put(p.id, (updatedAt: p.updatedAt, project: p));
          _nonActiveDeliverablesCache.remove(p.id);
          GlobalSearchService.invalidateProjectCache(this, p.id);
          _bumpProjectRevision(p.id);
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

      await _withIndexWriteLock(() async {
        final merged = <String, ProjectSummary>{
          for (final s in _index.projects) s.id: s,
        };
        for (final entry in updatedSummaries.entries) {
          final current = merged[entry.key];
          final incoming = entry.value;
          merged[entry.key] = current == null
              ? incoming
              : incoming.copyWith(
                  isStarred: current.isStarred,
                  trashedAt: current.trashedAt,
                );
        }
        _index = _index.copyWith(projects: merged.values.toList());
        await _storage.saveIndex(_index);
      });
      final currentProjectIds = _index.projects.map((s) => s.id).toSet();
      nextShas.removeWhere((id, _) => !currentProjectIds.contains(id));
      nextHashes.removeWhere((id, _) => !currentProjectIds.contains(id));
      _pendingSyncConflict = nextPendingConflict;

      var localModifiedSkippedCount = 0;
      if (!forceFullPull && skippedProjectIds.isNotEmpty) {
        for (final skippedId in skippedProjectIds) {
          final baselineHash = _githubSyncConfig.syncedContentHashes[skippedId];
          if (baselineHash == null || baselineHash.isEmpty) continue;
          final inMemoryProject = _activeProject?.id == skippedId
              ? _activeProject
              : _projectPreviewCache.get(skippedId)?.project;
          if (inMemoryProject != null &&
              computeProjectSemanticHash(inMemoryProject) != baselineHash) {
            localModifiedSkippedCount++;
          }
        }
      }

      final downloadedCount = pulled.length;
      final skippedCount = skippedProjectIds.length;
      final totalSyncedCount = downloadedCount + skippedCount;
      final details = <String>[];
      if (!forceFullPull && totalSyncedCount > 0) {
        details.add('实际下载 $downloadedCount 个，跳过未变更 $skippedCount 个');
      }
      if (localModifiedSkippedCount > 0) {
        details.add('保留 $localModifiedSkippedCount 个本地已修改项目');
      }
      if (backupCount > 0) details.add('已备份 $backupCount 个本地冲突项目');
      if (nextPendingConflict != null) details.add('保留 1 个待处理冲突');
      if (warnings.isNotEmpty) details.add('跳过 ${warnings.length} 个异常文件');
      final suffix = details.isEmpty ? '' : '（${details.join('，')}）';
      final summaryText = forceFullPull
          ? '已从 GitHub 强制全量拉取 $downloadedCount 个项目$suffix'
          : '已从 GitHub 拉取并同步 $totalSyncedCount 个项目$suffix';
      _githubSyncConfig = _githubSyncConfig.copyWith(
        lastSyncedAt: DateTime.now().toUtc(),
        lastSyncMessage: summaryText,
        remoteShas: Map<String, String>.unmodifiable(nextShas),
        syncedContentHashes: Map<String, String>.unmodifiable(nextHashes),
      );
      _recordSyncAudit(
        action: SyncAuditAction.manualPull,
        projectId: _activeProject?.id,
        projectName: _activeProject?.name,
        summary: summaryText,
      );
      await _persistSyncStateImmediately();
      _safeNotify();
      return totalSyncedCount;
    } catch (e) {
      _recordSyncAudit(
        action: SyncAuditAction.pullFailed,
        projectId: _activeProject?.id,
        projectName: _activeProject?.name,
        summary: '从 GitHub 拉取项目失败',
        detail: '$e',
      );
      await _persistSyncStateImmediately();
      rethrow;
    } finally {
      _setSyncingGitHub(false);
    }
  }

  /// 查找活动项目全部画布中指定节点及其所在画布 ID。
  ({MindCanvasSheet sheet, MindNode node})? _locateNodeInProject(
    MindMapProject project,
    String nodeId,
  ) {
    final activeNode = project.nodes[nodeId];
    if (activeNode != null) {
      final activeSheet = project.resolvedSheets.firstWhere(
        (s) => s.id == project.activeSheetId,
        orElse: () => MindCanvasSheet(
          id: project.activeSheetId,
          title: '画布 1',
          rootNodeId: project.rootNodeId,
          nodes: project.nodes,
        ),
      );
      return (sheet: activeSheet, node: activeNode);
    }
    for (final sheet in project.resolvedSheets) {
      final found = sheet.nodes[nodeId];
      if (found != null) return (sheet: sheet, node: found);
    }
    return null;
  }

  void _patchFileNodePayloadSilent(
    String projectId,
    String sheetId,
    String nodeId,
    NodePayload Function(NodePayload current) updater,
  ) {
    final project = _activeProject;
    if (project == null || project.id != projectId) return;
    final now = DateTime.now().toUtc();
    if (sheetId == project.activeSheetId) {
      final target = project.nodes[nodeId];
      if (target == null || target.kind != NodeKind.file) return;
      final nextNodes = Map<String, MindNode>.from(project.nodes);
      nextNodes[nodeId] = target.copyWith(
        payload: updater(target.payload ?? NodePayload()),
      );
      _activeProject = project.copyWith(nodes: nextNodes, updatedAt: now);
    } else {
      final nextSheets = <MindCanvasSheet>[];
      var changed = false;
      for (final sheet in project.resolvedSheets) {
        if (sheet.id != sheetId) {
          nextSheets.add(sheet);
          continue;
        }
        final target = sheet.nodes[nodeId];
        if (target == null || target.kind != NodeKind.file) {
          nextSheets.add(sheet);
          continue;
        }
        final nextNodes = Map<String, MindNode>.from(sheet.nodes);
        nextNodes[nodeId] = target.copyWith(
          payload: updater(target.payload ?? NodePayload()),
        );
        nextSheets.add(sheet.copyWith(nodes: nextNodes));
        changed = true;
      }
      if (!changed) return;
      _activeProject = project.copyWith(sheets: nextSheets, updatedAt: now);
    }
    _updateIndexSummaryFor(_activeProject!);
    _scheduleSave();
    _safeNotify();
  }

  /// 解析文件节点可用于在线查看/上传的原始字节（本地优先，其次公网直链或绑定的 GitHub 同步库）。
  Future<Uint8List?> resolveOnlineFileBytesForNode(MindNode node) async {
    final payload = node.payload;
    if (node.kind != NodeKind.file || payload == null) return null;
    final ref = payload.fileRef;
    final memKey = ref == null ? null : _webFileMemoryKeysByRefId[ref.id];
    final localBytes = await OnlineFileService.instance.readLocalFileBytes(
      ref?.localPath,
      webMemoryKey: memKey,
    );
    if (localBytes != null && localBytes.isNotEmpty) {
      return localBytes;
    }
    if (!payload.onlineViewable || !payload.hasOnlineSource) return null;
    return OnlineFileService.instance.fetchRemoteFileBytes(
      payload: payload,
      githubConfig: _githubSyncConfig,
      githubService: _githubSyncService,
      allowGitHubFallback: !isViewingSharedProject,
    );
  }

  /// 开启或关闭文件节点的「可在线查看」标记；开启且已配置 GitHub 同步时立即上传。
  Future<OnlineFileActionResult> setFileNodeOnlineViewable(
    String nodeId,
    bool enabled,
  ) async {
    final project = _activeProject;
    if (project == null) {
      return const OnlineFileActionResult(ok: false, message: '当前无活动项目');
    }
    final node = project.nodes[nodeId];
    if (node == null || node.kind != NodeKind.file) {
      return const OnlineFileActionResult(ok: false, message: '仅支持文件节点');
    }
    final payload = node.payload ?? NodePayload();
    if (!enabled) {
      final oldViewUrl = payload.onlineViewUrl?.trim();
      final oldRef = payload.fileRef;
      final nextRef = (oldRef != null &&
              oldViewUrl != null &&
              oldRef.webFallbackUrl?.trim() == oldViewUrl)
          ? oldRef.copyWith(webFallbackUrl: null)
          : oldRef;
      updateNodePayload(
        nodeId,
        payload.copyWith(
          onlineViewable: false,
          remoteRepoPath: null,
          remoteFileSha: null,
          remoteContentHash: null,
          onlineViewUrl: null,
          onlineDownloadUrl: null,
          remoteFileId: null,
          onlineUploadedAt: null,
          fileRef: nextRef,
        ),
      );
      return const OnlineFileActionResult(
        ok: true,
        message: '已取消在线查看标记',
      );
    }

    updateNodePayload(
      nodeId,
      payload.copyWith(onlineViewable: true),
    );
    if (_githubSyncConfig.enabled && _githubSyncConfig.isConfigured) {
      return uploadFileNodeToGitHub(nodeId);
    }
    return const OnlineFileActionResult(
      ok: true,
      message: '已标记为可在线查看；配置 GitHub 同步后将自动上传，也可直接生成临时在线直链',
    );
  }

  /// 将单个已标记的文件节点上传至绑定的 GitHub 同步仓库并写回元数据。
  Future<OnlineFileActionResult> uploadFileNodeToGitHub(
    String nodeId, {
    String? sheetId,
  }) async {
    final project = _activeProject;
    if (project == null) {
      return const OnlineFileActionResult(ok: false, message: '当前无活动项目');
    }
    if (!_githubSyncConfig.enabled || !_githubSyncConfig.isConfigured) {
      return const OnlineFileActionResult(
        ok: false,
        message: '尚未配置 GitHub 同步仓库，请先登录或使用临时在线直链',
      );
    }
    if (_uploadingOnlineFileNodeIds.contains(nodeId)) {
      return const OnlineFileActionResult(ok: false, message: '正在上传中，请稍候');
    }

    final located = sheetId != null
        ? (() {
            final s = project.resolvedSheets.cast<MindCanvasSheet?>().firstWhere(
                  (e) => e?.id == sheetId,
                  orElse: () => null,
                );
            final n = s?.nodes[nodeId];
            return (s != null && n != null) ? (sheet: s, node: n) : null;
          })()
        : _locateNodeInProject(project, nodeId);
    if (located == null || located.node.kind != NodeKind.file) {
      return const OnlineFileActionResult(ok: false, message: '未找到目标文件节点');
    }

    final targetSheetId = located.sheet.id;
    final node = located.node;
    final payload = node.payload ?? NodePayload();
    final ref = payload.fileRef;
    final fileName = (ref?.name ?? node.title).trim().isEmpty
        ? 'file.bin'
        : (ref?.name ?? node.title).trim();
    final memKey = ref == null ? null : _webFileMemoryKeysByRefId[ref.id];

    _uploadingOnlineFileNodeIds.add(nodeId);
    _safeNotify();
    try {
      final bytes = await OnlineFileService.instance.readLocalFileBytes(
        ref?.localPath,
        webMemoryKey: memKey,
        maxBytes: GitHubSyncService.maxBinaryUploadBytes,
      );
      if (bytes == null || bytes.isEmpty) {
        return const OnlineFileActionResult(
          ok: false,
          message: '无法读取本地文件（文件可能已移动或超过 20 MB 上限）',
        );
      }

      final hash = OnlineFileService.computeSha256Hex(bytes);
      if (payload.remoteRepoPath?.trim().isNotEmpty == true &&
          payload.remoteContentHash == hash &&
          payload.onlineViewUrl?.trim().isNotEmpty == true) {
        return OnlineFileActionResult(
          ok: true,
          message: '云端文件已是最新版本',
          onlineUrl: payload.onlineViewUrl,
        );
      }

      final remotePath = payload.remoteRepoPath?.trim().isNotEmpty == true
          ? payload.remoteRepoPath!.trim()
          : GitHubSyncService.buildAssetRemotePath(
              _githubSyncConfig,
              projectId: project.id,
              fileId: ref?.id ?? node.id,
              fileName: fileName,
            );
      final uploaded = await _githubSyncService.uploadBinaryFile(
        _githubSyncConfig,
        remotePath: remotePath,
        bytes: bytes,
        existingSha: payload.remoteFileSha,
      );
      final now = DateTime.now().toUtc();
      OnlineFileService.instance.cacheRemoteBytes(
        [
          hash,
          uploaded.sha,
          uploaded.downloadUrl,
          uploaded.htmlUrl,
          uploaded.remotePath,
        ].join('|'),
        bytes,
      );
      _patchFileNodePayloadSilent(
        project.id,
        targetSheetId,
        nodeId,
        (cur) => cur.copyWith(
          onlineViewable: true,
          remoteRepoPath: uploaded.remotePath,
          remoteFileSha: uploaded.sha,
          remoteContentHash: hash,
          onlineViewUrl: cur.remoteFileId != null
              ? cur.onlineViewUrl
              : uploaded.htmlUrl,
          onlineDownloadUrl: cur.remoteFileId != null
              ? cur.onlineDownloadUrl
              : uploaded.downloadUrl,
          onlineUploadedAt: now,
          fileSizeBytes: cur.fileSizeBytes ?? uploaded.sizeBytes,
          fileRef: (cur.fileRef ?? AttachmentRef(id: nodeId, name: fileName))
              .copyWith(
            webFallbackUrl: cur.remoteFileId != null
                ? cur.fileRef?.webFallbackUrl
                : uploaded.htmlUrl,
          ),
        ),
      );
      return OnlineFileActionResult(
        ok: true,
        message: '已上传「$fileName」至 GitHub 同步仓库',
        onlineUrl: uploaded.htmlUrl,
      );
    } catch (e) {
      return OnlineFileActionResult(
        ok: false,
        message: '上传至 GitHub 失败：$e',
      );
    } finally {
      _uploadingOnlineFileNodeIds.remove(nodeId);
      _safeNotify();
    }
  }

  /// 将文件节点上传至 ExMind 中转服务（`exmind.hljup.cn/api/share/files`），生成可直接在线查看与下载的公网直链。
  Future<OnlineFileActionResult> uploadFileNodeToRelay(
    String nodeId, {
    int ttlHours = ShareRelayService.defaultTtlHours,
    ShareRelayService? relayService,
  }) async {
    final project = _activeProject;
    if (project == null) {
      return const OnlineFileActionResult(ok: false, message: '当前无活动项目');
    }
    final node = project.nodes[nodeId];
    if (node == null || node.kind != NodeKind.file) {
      return const OnlineFileActionResult(ok: false, message: '仅支持文件节点');
    }
    if (_uploadingOnlineFileNodeIds.contains(nodeId)) {
      return const OnlineFileActionResult(ok: false, message: '正在上传中，请稍候');
    }
    final payload = node.payload ?? NodePayload();
    final ref = payload.fileRef;
    final fileName = (ref?.name ?? node.title).trim().isEmpty
        ? 'file.bin'
        : (ref?.name ?? node.title).trim();

    _uploadingOnlineFileNodeIds.add(nodeId);
    _safeNotify();
    try {
      final bytes = await resolveOnlineFileBytesForNode(node);
      if (bytes == null || bytes.isEmpty) {
        return const OnlineFileActionResult(
          ok: false,
          message: '无法读取文件内容（本地文件缺失或尚未同步）',
        );
      }
      if (bytes.length > ShareRelayService.maxFileUploadBytes) {
        return const OnlineFileActionResult(
          ok: false,
          message: '单个在线临时文件超过 15 MB 上限，请压缩后重试',
        );
      }
      final service = relayService ?? ShareRelayService();
      final uploaded = await service.uploadShareFile(
        bytes,
        fileName: fileName,
        mimeType: ref?.mimeType,
        ttlHours: ttlHours,
      );
      recordUploadedTempFileLink(
        uploaded,
        projectId: project.id,
        projectName: project.name,
      );
      final hash = OnlineFileService.computeSha256Hex(bytes);
      _patchFileNodePayloadSilent(
        project.id,
        project.activeSheetId,
        nodeId,
        (cur) => cur.copyWith(
          onlineViewable: true,
          onlineViewUrl: uploaded.viewUrl,
          onlineDownloadUrl: uploaded.downloadUrl,
          remoteFileId: uploaded.fileId,
          remoteContentHash: cur.remoteContentHash ?? hash,
          onlineUploadedAt: uploaded.createdAt.toUtc(),
          fileSizeBytes: cur.fileSizeBytes ?? uploaded.sizeBytes,
          fileRef: (cur.fileRef ?? AttachmentRef(id: nodeId, name: fileName))
              .copyWith(webFallbackUrl: uploaded.viewUrl),
        ),
      );
      return OnlineFileActionResult(
        ok: true,
        message: '已生成在线查看直链',
        onlineUrl: uploaded.viewUrl,
      );
    } on ShareRelayException catch (e) {
      return OnlineFileActionResult(ok: false, message: e.message);
    } catch (e) {
      return OnlineFileActionResult(ok: false, message: '生成在线直链失败：$e');
    } finally {
      _uploadingOnlineFileNodeIds.remove(nodeId);
      _safeNotify();
    }
  }

  /// 同步项目前自动上传所有已标记 `onlineViewable` 且有本地改动的文件节点到 GitHub 同步仓库。
  Future<int> uploadPendingOnlineFilesToGitHub() async {
    if (!_githubSyncConfig.enabled || !_githubSyncConfig.isConfigured) {
      return 0;
    }
    final initial = _activeProject;
    if (initial == null) return 0;

    final pending = <({String sheetId, String nodeId})>[];
    for (final sheet in initial.resolvedSheets) {
      for (final node in sheet.nodes.values) {
        final p = node.payload;
        if (node.kind == NodeKind.file && p != null && p.onlineViewable) {
          pending.add((sheetId: sheet.id, nodeId: node.id));
        }
      }
    }
    if (pending.isEmpty) return 0;

    var uploadedCount = 0;
    for (final task in pending) {
      if (_disposed || _activeProject?.id != initial.id) break;
      final res = await uploadFileNodeToGitHub(
        task.nodeId,
        sheetId: task.sheetId,
      );
      if (res.ok && res.message.startsWith('已上传')) {
        uploadedCount++;
      }
    }
    return uploadedCount;
  }

  void _upsertShareLinkRecord(ShareLinkRecord record) {
    final next = <ShareLinkRecord>[
      record,
      ..._shareLinkRecords.where(
        (existing) => !(existing.id == record.id && existing.kind == record.kind),
      ),
    ];
    _shareLinkRecords = List<ShareLinkRecord>.unmodifiable(
      next.length > MindMapController._maxShareLinkHistoryCount
          ? next.sublist(0, MindMapController._maxShareLinkHistoryCount)
          : next,
    );
    _shareSecretDirtyInSession = true;
    _scheduleAppearanceSave();
    _safeNotify();
  }

  /// 记录新建的导图快照分享链接（`deleteToken` 仅存本地偏好）。
  void recordCreatedShareLink(
    CreatedShareResult result, {
    String? projectId,
    String? projectName,
  }) {
    final uploadedFiles = result.uploadedFiles
        .map(
          (f) => ShareUploadedFileRecord(
            fileId: f.fileId,
            fileName: f.fileName,
            deleteToken: f.deleteToken,
          ),
        )
        .toList(growable: false);
    _upsertShareLinkRecord(
      ShareLinkRecord(
        id: result.shareId,
        kind: ShareLinkKind.mindMap,
        url: result.shareUrl,
        title: result.title.trim().isEmpty
            ? (projectName ?? '未命名导图')
            : result.title.trim(),
        projectId: projectId,
        projectName: projectName,
        createdAt: result.createdAt.toLocal(),
        expiresAt: result.expiresAt.toLocal(),
        sizeBytes: result.sizeBytes,
        deleteToken: result.deleteToken,
        uploadedFiles: List<ShareUploadedFileRecord>.unmodifiable(uploadedFiles),
      ),
    );
  }

  /// 记录新上传的独立临时在线文件直链。
  void recordUploadedTempFileLink(
    UploadedShareFileResult result, {
    String? projectId,
    String? projectName,
  }) {
    _upsertShareLinkRecord(
      ShareLinkRecord(
        id: result.fileId,
        kind: ShareLinkKind.tempFile,
        url: result.viewUrl,
        title: result.fileName.trim().isEmpty ? '未命名文件' : result.fileName.trim(),
        projectId: projectId,
        projectName: projectName,
        createdAt: result.createdAt.toLocal(),
        expiresAt: result.expiresAt.toLocal(),
        sizeBytes: result.sizeBytes,
        deleteToken: result.deleteToken,
      ),
    );
  }

  /// 将某条分享记录在本地标记为已撤销（如在创建弹窗中当场撤销）。
  void markShareLinkRevokedLocally(
    String id, {
    ShareLinkKind kind = ShareLinkKind.mindMap,
  }) {
    final now = DateTime.now();
    var changed = false;
    final next = _shareLinkRecords.map((item) {
      if (item.id != id || item.kind != kind || item.isRevoked) {
        return item;
      }
      changed = true;
      return item.copyWith(revokedAt: now, lastCheckedAt: now);
    }).toList(growable: false);
    if (!changed) return;
    _shareLinkRecords = List<ShareLinkRecord>.unmodifiable(next);
    _scheduleAppearanceSave();
    _safeNotify();
  }

  /// 撤销指定分享记录并同步更新本地状态。
  Future<ShareRevokeResult> revokeShareLinkRecord(
    ShareLinkRecord record, {
    ShareRelayService? relayService,
  }) async {
    final service = relayService ?? ShareRelayService();
    final res = await service.revokeShareRecord(record);
    if (res.ok || res.alreadyGone) {
      final now = DateTime.now();
      var changed = false;
      final next = _shareLinkRecords.map((item) {
        if (item.id != record.id || item.kind != record.kind) {
          return item;
        }
        changed = true;
        return item.copyWith(
          revokedAt: res.alreadyGone ? item.revokedAt : now,
          serverGone: res.alreadyGone || item.serverGone,
          lastCheckedAt: now,
        );
      }).toList(growable: false);
      if (changed) {
        _shareLinkRecords = List<ShareLinkRecord>.unmodifiable(next);
        _scheduleAppearanceSave();
        _safeNotify();
      }
    }
    return res;
  }

  /// 刷新有效分享链接的远端存活性（跳过已撤销、已失效或本地已过期的记录）。
  Future<({int active, int gone, int failed})> refreshShareLinkStatuses({
    String? projectId,
    ShareRelayService? relayService,
  }) async {
    final service = relayService ?? ShareRelayService();
    final now = DateTime.now();
    final targets = _shareLinkRecords
        .where((item) {
          if (projectId != null && item.projectId != projectId) return false;
          return item.isActiveAt(now);
        })
        .toList(growable: false);
    if (targets.isEmpty) {
      return (active: 0, gone: 0, failed: 0);
    }

    final updates = <String, ShareLinkRemoteStatus>{};
    var activeCount = 0;
    var goneCount = 0;
    var failedCount = 0;
    const batchSize = 6;
    for (var i = 0; i < targets.length; i += batchSize) {
      final slice = targets.skip(i).take(batchSize).toList(growable: false);
      final statuses = await Future.wait(
        slice.map(service.checkShareLinkStatus),
      );
      for (var j = 0; j < slice.length; j++) {
        final item = slice[j];
        final status = statuses[j];
        updates['${item.kind.name}:${item.id}'] = status;
        switch (status) {
          case ShareLinkRemoteStatus.active:
            activeCount++;
          case ShareLinkRemoteStatus.expired:
          case ShareLinkRemoteStatus.gone:
            goneCount++;
          case ShareLinkRemoteStatus.networkError:
            failedCount++;
        }
      }
    }

    final checkedAt = DateTime.now();
    final next = _shareLinkRecords.map((item) {
      final status = updates['${item.kind.name}:${item.id}'];
      if (status == null) return item;
      final markGone = status == ShareLinkRemoteStatus.expired ||
          status == ShareLinkRemoteStatus.gone;
      return item.copyWith(
        lastCheckedAt: checkedAt,
        serverGone: markGone || item.serverGone,
      );
    }).toList(growable: false);
    _shareLinkRecords = List<ShareLinkRecord>.unmodifiable(next);
    _scheduleAppearanceSave();
    _safeNotify();
    return (active: activeCount, gone: goneCount, failed: failedCount);
  }

  /// 从本地历史记录中移除单条分享记录。
  void removeShareLinkRecord(
    String id, {
    ShareLinkKind? kind,
  }) {
    final next = _shareLinkRecords
        .where(
          (item) => !(item.id == id && (kind == null || item.kind == kind)),
        )
        .toList(growable: false);
    if (next.length == _shareLinkRecords.length) return;
    _shareLinkRecords = List<ShareLinkRecord>.unmodifiable(next);
    _shareSecretDirtyInSession = true;
    _scheduleAppearanceSave();
    _safeNotify();
  }

  /// 清理已撤销、已失效或已过期的分享历史记录，返回清理条数。
  int clearInactiveShareLinkRecords({String? projectId}) {
    final now = DateTime.now();
    final next = _shareLinkRecords.where((item) {
      if (projectId != null && item.projectId != projectId) return true;
      return item.isActiveAt(now);
    }).toList(growable: false);
    final removed = _shareLinkRecords.length - next.length;
    if (removed <= 0) return 0;
    _shareLinkRecords = List<ShareLinkRecord>.unmodifiable(next);
    _shareSecretDirtyInSession = true;
    _scheduleAppearanceSave();
    _safeNotify();
    return removed;
  }
}
