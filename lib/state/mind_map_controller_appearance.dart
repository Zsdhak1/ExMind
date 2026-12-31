part of 'mind_map_controller.dart';

/// 外观、光影、整体缩放与本机偏好设置持久化。
extension MindMapControllerAppearance on MindMapController {
  Future<void> _loadAppearancePrefs() async {
    if (!persistAppearance) return;
    final inFlight = _appearanceLoadFuture;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final future = _loadAppearancePrefsInner();
    _appearanceLoadFuture = future;
    try {
      await future;
    } finally {
      if (identical(_appearanceLoadFuture, future)) {
        _appearanceLoadFuture = null;
      }
    }
  }

  Future<void> _loadAppearancePrefsInner() async {
    if (!persistAppearance) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final themeIdx = prefs.getInt(MindMapController._prefThemeMode);
      if (themeIdx != null &&
          themeIdx >= 0 &&
          themeIdx < ThemeMode.values.length) {
        themeMode = ThemeMode.values[themeIdx];
      }
      final savedStyleV3 =
          SurfaceTuning.tryDecodeStyle(prefs.get(SurfaceTuning.key));
      if (savedStyleV3 != null) {
        _surfaceStyle = savedStyleV3.style;
        _tactileMotionEnabled =
            prefs.getBool(MindMapController._prefTactileMotion) ?? true;
      } else {
        // 升级到 v3 时一次性将所有历史光影/手感预设覆写为「灵动」并开启阻尼手感。
        _surfaceStyle = SurfaceStyle.expressive;
        _tactileMotionEnabled = true;
        await prefs.setString(
          SurfaceTuning.key,
          SurfaceTuning.expressive.encode(),
        );
        await prefs.setBool(MindMapController._prefTactileMotion, true);
        await prefs.remove(SurfaceTuning.legacyKey);
        await prefs.remove(SurfaceTuning.legacyV2Key);
        await prefs.remove(MindMapController._prefSurfaceLighting);
        await prefs.remove(MindMapController._prefSurfaceFinish);
      }
      _aiCanvasEffectsEnabled =
          prefs.getBool(MindMapController._prefAiCanvasEffects) ?? true;
      _singleCharTypeToEditEnabled =
          prefs.getBool(MindMapController._prefSingleCharTypeToEdit) ?? true;
      final rawDefaultCanvasStyle =
          prefs.get(MindMapController._prefDefaultCanvasStyle);
      _defaultCanvasStyle = _decodeDefaultCanvasStyle(
        rawDefaultCanvasStyle is String ? rawDefaultCanvasStyle : null,
      );
      final wheelModeIdx = prefs.getInt(MindMapController._prefCanvasWheelMode);
      if (wheelModeIdx != null &&
          wheelModeIdx >= 0 &&
          wheelModeIdx < CanvasWheelMode.values.length) {
        _canvasWheelMode = CanvasWheelMode.values[wheelModeIdx];
      }
      final blankDoubleClickIdx = prefs.getInt(
        MindMapController._prefCanvasBlankDoubleClickAction,
      );
      if (blankDoubleClickIdx != null &&
          blankDoubleClickIdx >= 0 &&
          blankDoubleClickIdx < CanvasBlankDoubleClickAction.values.length) {
        _canvasBlankDoubleClickAction =
            CanvasBlankDoubleClickAction.values[blankDoubleClickIdx];
      }
      _trayKeepAliveEnabled =
          prefs.getBool(MindMapController._prefTrayKeepAlive) ?? true;
      final densityIdx = prefs.getInt(MindMapController._prefDensity);
      if (densityIdx != null &&
          densityIdx >= 0 &&
          densityIdx < AetherDensity.values.length) {
        _density = AetherDensity.values[densityIdx];
      }
      final seedVal = prefs.getInt(MindMapController._prefAccentSeed);
      if (seedVal != null) {
        _accentSeed = Color(seedVal);
      }
      final savedScale = prefs.getDouble(MindMapController._prefUiScale);
      if (savedScale != null && savedScale.isFinite) {
        _uiScale = savedScale.clamp(0.75, 1.50);
        uiScaleListenable.value = _uiScale;
      }
      _webEphemeralCredentials =
          prefs.getBool(MindMapController._prefWebEphemeralCredentials) ??
              false;
      final useCredentialStore = _useCredentialStoreForPersistence;
      final rawAiConfigV2 = prefs.getString(MindMapController._prefAiConfigV2);
      final hasLegacyApiKeyPref =
          prefs.containsKey(MindMapController._prefAiApiKey);
      final legacyStandaloneApiKey =
          prefs.getString(MindMapController._prefAiApiKey)?.trim() ?? '';
      if (rawAiConfigV2 != null && rawAiConfigV2.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawAiConfigV2);
          if (decoded is Map<String, dynamic>) {
            _aiConfig = AiConfig.fromJson(decoded);
            if (_aiConfig.apiKey.trim().isEmpty &&
                legacyStandaloneApiKey.isNotEmpty) {
              _aiConfig = _aiConfig.copyWith(apiKey: legacyStandaloneApiKey);
            }
          } else {
            _loadLegacyAiConfig(prefs);
          }
        } catch (_) {
          _loadLegacyAiConfig(prefs);
        }
      } else {
        _loadLegacyAiConfig(prefs);
      }
      _aiContextScope = AiContextScopeX.fromRaw(
        prefs.get(MindMapController._prefAiContextScope),
      );
      final savedFetchWebLinks =
          prefs.get(MindMapController._prefAiFetchWebLinks);
      _aiFetchWebLinks = savedFetchWebLinks is bool ? savedFetchWebLinks : false;
      final migrationFailures = <String>[];
      final readFailures = <String>[];
      if (useCredentialStore) {
        final aiRes = await _loadAndMigrateAiSecrets(
          prefs,
          rawAiConfigV2: rawAiConfigV2,
          hasLegacyApiKeyPref: hasLegacyApiKeyPref,
        );
        if (aiRes.readFailed) {
          readFailures.add('AI API Key');
        } else if (!aiRes.persisted) {
          migrationFailures.add('AI API Key');
        }
      }
      _mcpEnabled = prefs.getBool(MindMapController._prefMcpEnabled) ?? true;
      final savedMcpPort = prefs.getInt(MindMapController._prefMcpPort);
      if (savedMcpPort != null &&
          savedMcpPort >= 1024 &&
          savedMcpPort <= 65535) {
        _mcpPort = savedMcpPort;
      }
      _customTemplates = NodeTemplate.decodeCustomList(
        prefs.getString(MindMapController._prefCustomTemplates),
      );
      final rawGitHubSyncConfig =
          prefs.getString(MindMapController._prefGitHubSyncConfig);
      _githubSyncConfig = GitHubSyncConfig.decodeJson(rawGitHubSyncConfig);
      if (useCredentialStore) {
        final ghRes = await _loadAndMigrateGitHubSecret(
          prefs,
          rawGitHubSyncConfig: rawGitHubSyncConfig,
        );
        if (ghRes.readFailed) {
          readFailures.add('GitHub Token');
        } else if (!ghRes.persisted) {
          migrationFailures.add('GitHub Token');
        }
      }
      _onboardingCompleted =
          prefs.getBool(MindMapController._prefOnboardingCompleted) ?? false;
      final savedNotePreview =
          prefs.getBool(MindMapController._prefInspectorNotePreview) ?? false;
      final notePreviewChanged = savedNotePreview != _inspectorNotePreview;
      _inspectorNotePreview = savedNotePreview;
      final savedStartupView = _readEnumPref<StartupViewMode>(
        prefs,
        MindMapController._prefStartupView,
        StartupViewMode.values,
        StartupViewMode.lastProject,
      );
      final savedSortOrder = _readEnumPref<ProjectSortOrder>(
        prefs,
        MindMapController._prefProjectHomeSortOrder,
        ProjectSortOrder.values,
        ProjectSortOrder.updatedDesc,
      );
      final savedMinimapVisible = _readBoolPref(
        prefs,
        MindMapController._prefWorkspaceMinimapVisible,
        false,
      );
      final savedLeftSidebarVisible = _readBoolPref(
        prefs,
        MindMapController._prefWorkspaceLeftSidebarVisible,
        false,
      );
      final savedInspectorVisible = _readBoolPref(
        prefs,
        MindMapController._prefWorkspaceInspectorVisible,
        false,
      );
      final workspacePrefsChanged = savedStartupView != _startupView ||
          savedSortOrder != _projectHomeSortOrder ||
          savedMinimapVisible != _workspaceMinimapVisible ||
          savedLeftSidebarVisible != _workspaceLeftSidebarVisible ||
          savedInspectorVisible != _workspaceInspectorVisible;
      _startupView = savedStartupView;
      _projectHomeSortOrder = savedSortOrder;
      _workspaceMinimapVisible = savedMinimapVisible;
      _workspaceLeftSidebarVisible = savedLeftSidebarVisible;
      _workspaceInspectorVisible = savedInspectorVisible;
      final rawShareHistory =
          prefs.getString(MindMapController._prefShareLinkHistory);
      _shareLinkRecords = ShareLinkRecord.decodeList(rawShareHistory);
      if (useCredentialStore) {
        final shareRes = await _loadAndMigrateShareSecrets(
          prefs,
          rawShareHistory: rawShareHistory,
        );
        if (shareRes.readFailed) {
          readFailures.add('分享撤销令牌');
        } else if (!shareRes.persisted) {
          migrationFailures.add('分享撤销令牌');
        }
      }
      if (readFailures.isNotEmpty || migrationFailures.isNotEmpty) {
        final parts = <String>[
          if (readFailures.isNotEmpty) '读取失败（${readFailures.join('、')}）',
          if (migrationFailures.isNotEmpty)
            '写入失败（${migrationFailures.join('、')}）',
        ];
        _reportCredentialStorageFailure(
          '系统安全存储${parts.join('，')}，已保留原有本地凭证配置，请检查系统密钥库后重试。',
        );
      } else {
        _clearCredentialStorageWarning();
      }
      _syncAuditLog = SyncAuditEntry.decodeList(
        prefs.getString(MindMapController._prefGitHubSyncAudit),
      );
      _bumpAppearanceRevision();
      if (notePreviewChanged || workspacePrefsChanged) _safeNotify();
    } catch (_) {
      // 忽略偏好读取异常，回退默认外观设置。
    }
  }

  T _readEnumPref<T extends Enum>(
    SharedPreferences prefs,
    String key,
    List<T> values,
    T fallback,
  ) {
    final raw = prefs.get(key);
    if (raw is String) {
      for (final value in values) {
        if (value.name == raw) return value;
      }
      return fallback;
    }
    if (raw is int && raw >= 0 && raw < values.length) {
      return values[raw];
    }
    return fallback;
  }

  bool _readBoolPref(
    SharedPreferences prefs,
    String key,
    bool fallback,
  ) {
    final raw = prefs.get(key);
    return raw is bool ? raw : fallback;
  }

  /// 是否使用 [CredentialStore] 持久化敏感凭证：
  /// - 原生平台（非临时存储）始终启用；
  /// - Web 端（临时 `sessionStorage`）仅在用户显式开启「仅当前标签页保留凭证」时启用，
  ///   默认保留现有 `localStorage` 跨标签页登录态，避免升级后关标签即登出。
  bool get _useCredentialStoreForPersistence =>
      !_credentialStore.isEphemeral || _webEphemeralCredentials;

  void _reportCredentialStorageFailure(String message) {
    _credentialStorageWarning = message;
    _credentialWarningRevision++;
    _safeNotify();
  }

  void _clearCredentialStorageWarning() {
    if (_credentialStorageWarning == null) return;
    _credentialStorageWarning = null;
    _safeNotify();
  }

  void setWebEphemeralCredentials(bool enabled) {
    if (_webEphemeralCredentials == enabled) return;
    _webEphemeralCredentials = enabled;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  Future<({String? value, bool failed})> _safeCredentialRead(String key) async {
    try {
      return (value: await _credentialStore.read(key), failed: false);
    } catch (_) {
      return (value: null, failed: true);
    }
  }

  Future<bool> _safeCredentialWrite(String key, String value) async {
    try {
      await _credentialStore.write(key, value);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _safeCredentialDelete(String key) async {
    try {
      await _credentialStore.delete(key);
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, String> _decodeStringMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, String>{};
      final result = <String, String>{};
      for (final entry in decoded.entries) {
        final k = entry.key.toString().trim();
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          result[k] = v;
        }
      }
      return result;
    } catch (_) {
      return const <String, String>{};
    }
  }

  bool _rawAiConfigContainsApiKey(String? raw) {
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      if (decoded.containsKey('apiKey')) return true;
      final providers = decoded['providers'];
      if (providers is List) {
        for (final item in providers) {
          if (item is Map && item.containsKey('apiKey')) return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  bool _rawGitHubConfigContainsToken(String? raw) {
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded.containsKey('token');
    } catch (_) {
      return false;
    }
  }

  bool _rawShareHistoryContainsDeleteToken(String? raw) {
    if (raw == null || raw.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return false;
      for (final item in decoded) {
        if (item is! Map) continue;
        if (item.containsKey('deleteToken')) return true;
        final files = item['uploadedFiles'];
        if (files is List) {
          for (final file in files) {
            if (file is Map && file.containsKey('deleteToken')) return true;
          }
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<({bool persisted, bool readFailed})> _loadAndMigrateAiSecrets(
    SharedPreferences prefs, {
    required String? rawAiConfigV2,
    required bool hasLegacyApiKeyPref,
  }) async {
    final readResult =
        await _safeCredentialRead(MindMapController._secretAiApiKeys);
    _aiSecretReadFailed = readResult.failed;
    final storedKeys = _decodeStringMap(readResult.value);
    if (storedKeys.isNotEmpty) {
      _hadStoredAiSecret = true;
    }
    final mergedKeys = <String, String>{...storedKeys};
    var hasLegacySecretsToPersist = false;
    for (final profile in _aiConfig.resolvedProviders) {
      final legacyKey = profile.apiKey.trim();
      if (legacyKey.isNotEmpty && !mergedKeys.containsKey(profile.id)) {
        mergedKeys[profile.id] = legacyKey;
        hasLegacySecretsToPersist = true;
      }
    }
    if (mergedKeys.isNotEmpty) {
      _aiConfig = _aiConfig.withProviderApiKeys(mergedKeys);
    }

    if (readResult.failed) {
      return (persisted: false, readFailed: true);
    }

    var persisted = true;
    if (hasLegacySecretsToPersist) {
      persisted = await _safeCredentialWrite(
        MindMapController._secretAiApiKeys,
        jsonEncode(mergedKeys),
      );
      if (persisted) {
        _hadStoredAiSecret = true;
      }
    }
    if (!persisted) return (persisted: false, readFailed: false);

    final rawHadApiKey = _rawAiConfigContainsApiKey(rawAiConfigV2);
    if (hasLegacyApiKeyPref) {
      await prefs.remove(MindMapController._prefAiApiKey);
    }
    if (rawHadApiKey || (rawAiConfigV2 == null && hasLegacyApiKeyPref)) {
      await prefs.setString(
        MindMapController._prefAiConfigV2,
        jsonEncode(_aiConfig.toJson()),
      );
    }
    return (persisted: true, readFailed: false);
  }

  Future<({bool persisted, bool readFailed})> _loadAndMigrateGitHubSecret(
    SharedPreferences prefs, {
    required String? rawGitHubSyncConfig,
  }) async {
    final legacyToken = _githubSyncConfig.token.trim();
    final readResult =
        await _safeCredentialRead(MindMapController._secretGitHubToken);
    _githubSecretReadFailed = readResult.failed;
    final storedToken = readResult.value?.trim() ?? '';
    if (storedToken.isNotEmpty) {
      _hadStoredGitHubSecret = true;
    }
    final effectiveToken = storedToken.isNotEmpty ? storedToken : legacyToken;
    if (effectiveToken != _githubSyncConfig.token) {
      _githubSyncConfig = _githubSyncConfig.copyWith(token: effectiveToken);
    }

    if (readResult.failed) {
      return (persisted: false, readFailed: true);
    }

    var persisted = true;
    if (legacyToken.isNotEmpty && storedToken.isEmpty) {
      persisted = await _safeCredentialWrite(
        MindMapController._secretGitHubToken,
        legacyToken,
      );
      if (persisted) {
        _hadStoredGitHubSecret = true;
      }
    }
    if (!persisted) return (persisted: false, readFailed: false);

    if (_rawGitHubConfigContainsToken(rawGitHubSyncConfig)) {
      await prefs.setString(
        MindMapController._prefGitHubSyncConfig,
        _githubSyncConfig.encodeJson(),
      );
    }
    return (persisted: true, readFailed: false);
  }

  Future<({bool persisted, bool readFailed})> _loadAndMigrateShareSecrets(
    SharedPreferences prefs, {
    required String? rawShareHistory,
  }) async {
    final storedShareTokens = <String, String>{};
    final storedFileTokens = <String, String>{};
    final readResult = await _safeCredentialRead(
      MindMapController._secretShareDeleteTokens,
    );
    _shareSecretReadFailed = readResult.failed;
    final rawSecret = readResult.value;
    if (rawSecret != null && rawSecret.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSecret);
        if (decoded is Map) {
          final rawShares = decoded['shares'];
          if (rawShares is Map) {
            for (final entry in rawShares.entries) {
              final k = entry.key.toString().trim();
              final v = entry.value?.toString().trim() ?? '';
              if (k.isNotEmpty && v.isNotEmpty) storedShareTokens[k] = v;
            }
          }
          final rawFiles = decoded['files'];
          if (rawFiles is Map) {
            for (final entry in rawFiles.entries) {
              final k = entry.key.toString().trim();
              final v = entry.value?.toString().trim() ?? '';
              if (k.isNotEmpty && v.isNotEmpty) storedFileTokens[k] = v;
            }
          }
        }
      } catch (_) {}
    }
    if (storedShareTokens.isNotEmpty || storedFileTokens.isNotEmpty) {
      _hadStoredShareSecret = true;
    }

    final mergedShareTokens = <String, String>{...storedShareTokens};
    final mergedFileTokens = <String, String>{...storedFileTokens};
    var hasLegacySecretsToPersist = false;

    for (final record in _shareLinkRecords) {
      final legacyShareToken = record.deleteToken?.trim() ?? '';
      if (legacyShareToken.isNotEmpty &&
          !mergedShareTokens.containsKey(record.id)) {
        mergedShareTokens[record.id] = legacyShareToken;
        hasLegacySecretsToPersist = true;
      }
      for (final file in record.uploadedFiles) {
        final fileKey = '${record.id}::${file.fileId}';
        final legacyFileToken = file.deleteToken.trim();
        if (legacyFileToken.isNotEmpty &&
            !mergedFileTokens.containsKey(fileKey)) {
          mergedFileTokens[fileKey] = legacyFileToken;
          hasLegacySecretsToPersist = true;
        }
      }
    }

    if (mergedShareTokens.isNotEmpty || mergedFileTokens.isNotEmpty) {
      _shareLinkRecords = List<ShareLinkRecord>.unmodifiable(
        _shareLinkRecords.map((record) {
          final nextDeleteToken =
              mergedShareTokens[record.id] ?? record.deleteToken;
          final nextFiles = record.uploadedFiles
              .map((file) {
                final fileKey = '${record.id}::${file.fileId}';
                final token = mergedFileTokens[fileKey];
                if (token == null || token == file.deleteToken) return file;
                return file.copyWith(deleteToken: token);
              })
              .toList(growable: false);
          return record.copyWith(
            deleteToken: nextDeleteToken,
            uploadedFiles: List<ShareUploadedFileRecord>.unmodifiable(
              nextFiles,
            ),
          );
        }),
      );
    }

    if (readResult.failed) {
      return (persisted: false, readFailed: true);
    }

    var persisted = true;
    if (hasLegacySecretsToPersist) {
      persisted = await _safeCredentialWrite(
        MindMapController._secretShareDeleteTokens,
        jsonEncode(<String, dynamic>{
          'shares': mergedShareTokens,
          'files': mergedFileTokens,
        }),
      );
      if (persisted) {
        _hadStoredShareSecret = true;
      }
    }
    if (!persisted) return (persisted: false, readFailed: false);

    if (_rawShareHistoryContainsDeleteToken(rawShareHistory)) {
      await prefs.setString(
        MindMapController._prefShareLinkHistory,
        ShareLinkRecord.encodeList(_shareLinkRecords),
      );
    }
    return (persisted: true, readFailed: false);
  }

  Future<({
    bool aiSaved,
    bool githubSaved,
    bool shareSaved,
    List<String> failedDomains,
  })> _saveSecretsToCredentialStore({
    required bool existingAiHasPlaintext,
    required bool existingGitHubHasPlaintext,
    required bool existingShareHasPlaintext,
  }) async {
    final failedDomains = <String>[];

    final aiKeys = <String, String>{};
    for (final profile in _aiConfig.resolvedProviders) {
      final key = profile.apiKey.trim();
      if (key.isNotEmpty) {
        aiKeys[profile.id] = key;
      }
    }
    bool aiSaved;
    if (_aiSecretReadFailed && !_aiSecretDirtyInSession) {
      aiSaved = false;
      failedDomains.add('AI API Key');
    } else if (aiKeys.isNotEmpty) {
      aiSaved = await _safeCredentialWrite(
        MindMapController._secretAiApiKeys,
        jsonEncode(aiKeys),
      );
      if (aiSaved) {
        _hadStoredAiSecret = true;
        _aiSecretReadFailed = false;
      } else {
        failedDomains.add('AI API Key');
      }
    } else if (_hadStoredAiSecret ||
        existingAiHasPlaintext ||
        _aiSecretReadFailed) {
      aiSaved = await _safeCredentialDelete(MindMapController._secretAiApiKeys);
      if (aiSaved) {
        _hadStoredAiSecret = false;
        _aiSecretReadFailed = false;
      } else {
        failedDomains.add('AI API Key');
      }
    } else {
      aiSaved = true;
    }

    final ghToken = _githubSyncConfig.token.trim();
    bool githubSaved;
    if (_githubSecretReadFailed && !_githubSecretDirtyInSession) {
      githubSaved = false;
      failedDomains.add('GitHub Token');
    } else if (ghToken.isNotEmpty) {
      githubSaved = await _safeCredentialWrite(
        MindMapController._secretGitHubToken,
        ghToken,
      );
      if (githubSaved) {
        _hadStoredGitHubSecret = true;
        _githubSecretReadFailed = false;
      } else {
        failedDomains.add('GitHub Token');
      }
    } else if (_hadStoredGitHubSecret ||
        existingGitHubHasPlaintext ||
        _githubSecretReadFailed) {
      githubSaved =
          await _safeCredentialDelete(MindMapController._secretGitHubToken);
      if (githubSaved) {
        _hadStoredGitHubSecret = false;
        _githubSecretReadFailed = false;
      } else {
        failedDomains.add('GitHub Token');
      }
    } else {
      githubSaved = true;
    }

    final shareTokens = <String, String>{};
    final fileTokens = <String, String>{};
    for (final record in _shareLinkRecords) {
      final tok = record.deleteToken?.trim() ?? '';
      if (tok.isNotEmpty) {
        shareTokens[record.id] = tok;
      }
      for (final file in record.uploadedFiles) {
        final fTok = file.deleteToken.trim();
        if (fTok.isNotEmpty) {
          fileTokens['${record.id}::${file.fileId}'] = fTok;
        }
      }
    }
    bool shareSaved;
    if (_shareSecretReadFailed && !_shareSecretDirtyInSession) {
      shareSaved = false;
      failedDomains.add('分享撤销令牌');
    } else if (shareTokens.isNotEmpty || fileTokens.isNotEmpty) {
      shareSaved = await _safeCredentialWrite(
        MindMapController._secretShareDeleteTokens,
        jsonEncode(<String, dynamic>{
          'shares': shareTokens,
          'files': fileTokens,
        }),
      );
      if (shareSaved) {
        _hadStoredShareSecret = true;
        _shareSecretReadFailed = false;
      } else {
        failedDomains.add('分享撤销令牌');
      }
    } else if (_hadStoredShareSecret ||
        existingShareHasPlaintext ||
        _shareSecretReadFailed) {
      shareSaved = await _safeCredentialDelete(
        MindMapController._secretShareDeleteTokens,
      );
      if (shareSaved) {
        _hadStoredShareSecret = false;
        _shareSecretReadFailed = false;
      } else {
        failedDomains.add('分享撤销令牌');
      }
    } else {
      shareSaved = true;
    }

    return (
      aiSaved: aiSaved,
      githubSaved: githubSaved,
      shareSaved: shareSaved,
      failedDomains: failedDomains,
    );
  }

  Future<void> _clearEphemeralCredentialStore() async {
    if (_hadStoredAiSecret) {
      if (await _safeCredentialDelete(MindMapController._secretAiApiKeys)) {
        _hadStoredAiSecret = false;
      }
    }
    if (_hadStoredGitHubSecret) {
      if (await _safeCredentialDelete(MindMapController._secretGitHubToken)) {
        _hadStoredGitHubSecret = false;
      }
    }
    if (_hadStoredShareSecret) {
      if (await _safeCredentialDelete(
        MindMapController._secretShareDeleteTokens,
      )) {
        _hadStoredShareSecret = false;
      }
    }
  }

  void _loadLegacyAiConfig(SharedPreferences prefs) {
    final savedBaseUrl = prefs.getString(MindMapController._prefAiBaseUrl);
    final savedApiKey = prefs.getString(MindMapController._prefAiApiKey);
    final savedModel = prefs.getString(MindMapController._prefAiModel);
    final savedTemp = prefs.getDouble(MindMapController._prefAiTemperature);
    if (savedBaseUrl != null ||
        savedApiKey != null ||
        savedModel != null ||
        savedTemp != null) {
      _aiConfig = _aiConfig.copyWith(
        baseUrl: savedBaseUrl ?? _aiConfig.baseUrl,
        apiKey: savedApiKey ?? _aiConfig.apiKey,
        model: savedModel ?? _aiConfig.model,
        temperature: savedTemp != null && savedTemp.isFinite
            ? savedTemp.clamp(0.0, 1.5)
            : _aiConfig.temperature,
      );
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
    final loadFuture = _appearanceLoadFuture;
    if (loadFuture != null) {
      await loadFuture;
    }
    final nextSave =
        _appearanceSaveChain.then((_) => _saveAppearancePrefsLocked());
    _appearanceSaveChain = nextSave.catchError((_) {});
    return nextSave;
  }

  Future<void> _saveAppearancePrefsLocked() async {
    if (!persistAppearance) return;
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      // 忽略偏好读取异常，不影响导图主流程。
    }

    final useCredentialStore = _useCredentialStoreForPersistence;
    final existingAiHasPlaintext = prefs != null &&
        (prefs.containsKey(MindMapController._prefAiApiKey) ||
            _rawAiConfigContainsApiKey(
              prefs.getString(MindMapController._prefAiConfigV2),
            ));
    final existingGitHubHasPlaintext = prefs != null &&
        _rawGitHubConfigContainsToken(
          prefs.getString(MindMapController._prefGitHubSyncConfig),
        );
    final existingShareHasPlaintext = prefs != null &&
        _rawShareHistoryContainsDeleteToken(
          prefs.getString(MindMapController._prefShareLinkHistory),
        );

    // 关键顺序：先写入系统安全存储并逐项校验结果，只有对应凭证写入成功后，
    // 才允许在 SharedPreferences 中移除或覆写原本含明文密钥的 JSON。
    ({
      bool aiSaved,
      bool githubSaved,
      bool shareSaved,
      List<String> failedDomains,
    })? secretSave;
    if (useCredentialStore) {
      secretSave = await _saveSecretsToCredentialStore(
        existingAiHasPlaintext: existingAiHasPlaintext,
        existingGitHubHasPlaintext: existingGitHubHasPlaintext,
        existingShareHasPlaintext: existingShareHasPlaintext,
      );
      if (secretSave.failedDomains.isNotEmpty) {
        _reportCredentialStorageFailure(
          '系统安全存储写入失败（${secretSave.failedDomains.join('、')}），已保留原有本地凭证配置，请检查系统密钥库后重试。',
        );
      } else {
        _clearCredentialStorageWarning();
      }
    } else {
      _clearCredentialStorageWarning();
    }

    if (prefs == null) return;
    try {
      await prefs.setInt(MindMapController._prefThemeMode, themeMode.index);
      await prefs.setString(
        SurfaceTuning.key,
        SurfaceTuning.ofStyle(_surfaceStyle).encode(),
      );
      await prefs.setBool(
        MindMapController._prefTactileMotion,
        _tactileMotionEnabled,
      );
      await prefs.setBool(
        MindMapController._prefAiCanvasEffects,
        _aiCanvasEffectsEnabled,
      );
      await prefs.setBool(
        MindMapController._prefSingleCharTypeToEdit,
        _singleCharTypeToEditEnabled,
      );
      await prefs.setString(
        MindMapController._prefDefaultCanvasStyle,
        _encodeDefaultCanvasStyle(_defaultCanvasStyle),
      );
      await prefs.setInt(
        MindMapController._prefCanvasWheelMode,
        _canvasWheelMode.index,
      );
      await prefs.setInt(
        MindMapController._prefCanvasBlankDoubleClickAction,
        _canvasBlankDoubleClickAction.index,
      );
      await prefs.setInt(MindMapController._prefDensity, _density.index);
      await prefs.setInt(
        MindMapController._prefAccentSeed,
        _accentSeed.toARGB32(),
      );
      await prefs.setDouble(MindMapController._prefUiScale, _uiScale);
      await prefs.setBool(
        MindMapController._prefWebEphemeralCredentials,
        _webEphemeralCredentials,
      );
      await prefs.setString(
        MindMapController._prefAiBaseUrl,
        _aiConfig.baseUrl,
      );
      await prefs.setString(MindMapController._prefAiModel, _aiConfig.model);
      await prefs.setDouble(
        MindMapController._prefAiTemperature,
        _aiConfig.temperature,
      );
      await prefs.setString(
        MindMapController._prefAiContextScope,
        _aiContextScope.name,
      );
      await prefs.setBool(
        MindMapController._prefAiFetchWebLinks,
        _aiFetchWebLinks,
      );
      await prefs.setBool(MindMapController._prefMcpEnabled, _mcpEnabled);
      await prefs.setInt(MindMapController._prefMcpPort, _mcpPort);
      await prefs.setBool(
        MindMapController._prefTrayKeepAlive,
        _trayKeepAliveEnabled,
      );
      await prefs.setString(
        MindMapController._prefCustomTemplates,
        NodeTemplate.encodeCustomList(_customTemplates),
      );
      await prefs.setBool(
        MindMapController._prefOnboardingCompleted,
        _onboardingCompleted,
      );
      await prefs.setBool(
        MindMapController._prefInspectorNotePreview,
        _inspectorNotePreview,
      );
      await prefs.setString(
        MindMapController._prefStartupView,
        _startupView.name,
      );
      await prefs.setString(
        MindMapController._prefProjectHomeSortOrder,
        _projectHomeSortOrder.name,
      );
      await prefs.setBool(
        MindMapController._prefWorkspaceMinimapVisible,
        _workspaceMinimapVisible,
      );
      await prefs.setBool(
        MindMapController._prefWorkspaceLeftSidebarVisible,
        _workspaceLeftSidebarVisible,
      );
      await prefs.setBool(
        MindMapController._prefWorkspaceInspectorVisible,
        _workspaceInspectorVisible,
      );
      await prefs.setString(
        MindMapController._prefGitHubSyncAudit,
        SyncAuditEntry.encodeList(_syncAuditLog),
      );

      if (useCredentialStore) {
        final res = secretSave!;
        if (res.aiSaved) {
          await prefs.setString(
            MindMapController._prefAiConfigV2,
            jsonEncode(_aiConfig.toJson()),
          );
          if (prefs.containsKey(MindMapController._prefAiApiKey)) {
            await prefs.remove(MindMapController._prefAiApiKey);
          }
        } else if (!existingAiHasPlaintext) {
          await prefs.setString(
            MindMapController._prefAiConfigV2,
            jsonEncode(_aiConfig.toJson()),
          );
        }

        if (res.githubSaved || !existingGitHubHasPlaintext) {
          await prefs.setString(
            MindMapController._prefGitHubSyncConfig,
            _githubSyncConfig.encodeJson(),
          );
        }

        if (res.shareSaved || !existingShareHasPlaintext) {
          await prefs.setString(
            MindMapController._prefShareLinkHistory,
            ShareLinkRecord.encodeList(_shareLinkRecords),
          );
        }
      } else {
        // Web 默认保留现有 localStorage 跨标签页持久化行为，不无感删旧导致关标签即登出。
        await prefs.setString(
          MindMapController._prefAiConfigV2,
          jsonEncode(_aiConfig.toJson(includeSecrets: true)),
        );
        if (prefs.containsKey(MindMapController._prefAiApiKey)) {
          await prefs.remove(MindMapController._prefAiApiKey);
        }
        await prefs.setString(
          MindMapController._prefGitHubSyncConfig,
          _githubSyncConfig.encodeJson(includeSecrets: true),
        );
        await prefs.setString(
          MindMapController._prefShareLinkHistory,
          ShareLinkRecord.encodeList(_shareLinkRecords, includeSecrets: true),
        );
        await _clearEphemeralCredentialStore();
      }
    } catch (_) {
      // 忽略偏好写入异常，不影响导图主流程。
    }
  }

  void setInspectorNotePreview(bool preview) {
    if (_inspectorNotePreview == preview) return;
    _inspectorNotePreview = preview;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setStartupView(StartupViewMode mode) {
    if (_startupView == mode) return;
    _startupView = mode;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setProjectHomeSortOrder(ProjectSortOrder order) {
    if (_projectHomeSortOrder == order) return;
    _projectHomeSortOrder = order;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setWorkspaceMinimapVisible(bool visible) {
    if (_workspaceMinimapVisible == visible) return;
    _workspaceMinimapVisible = visible;
    _scheduleAppearanceSave();
  }

  void setWorkspaceLeftSidebarVisible(bool visible) {
    if (_workspaceLeftSidebarVisible == visible) return;
    _workspaceLeftSidebarVisible = visible;
    _scheduleAppearanceSave();
  }

  void setWorkspaceInspectorVisible(bool visible) {
    if (_workspaceInspectorVisible == visible) return;
    _workspaceInspectorVisible = visible;
    _scheduleAppearanceSave();
  }

  void markOnboardingCompleted() {
    if (_onboardingCompleted) return;
    _onboardingCompleted = true;
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setThemeMode(ThemeMode mode) {
    if (themeMode == mode) return;
    themeMode = mode;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void toggleThemeMode({Brightness? currentBrightness}) {
    if (currentBrightness != null) {
      setThemeMode(
        currentBrightness == Brightness.dark
            ? ThemeMode.light
            : ThemeMode.dark,
      );
      return;
    }
    setThemeMode(
      themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  void setSurfaceStyle(SurfaceStyle style) {
    if (_surfaceStyle == style) return;
    _surfaceStyle = style;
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

  void setAiCanvasEffectsEnabled(bool enabled) {
    if (_aiCanvasEffectsEnabled == enabled) return;
    _aiCanvasEffectsEnabled = enabled;
    if (!enabled) {
      _aiThinkingNodeIds.value = const <String>{};
      _aiCanvasEffect.value = null;
    }
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setSingleCharTypeToEditEnabled(bool enabled) {
    if (_singleCharTypeToEditEnabled == enabled) return;
    _singleCharTypeToEditEnabled = enabled;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  static CanvasStyle _sanitizeDefaultCanvasStyle(CanvasStyle style) {
    final validScheme = NodePalette.colorSchemes.any(
      (s) => s.id == style.colorSchemeId,
    );
    final validFont =
        CanvasStyle.globalFontFamilies.contains(style.globalFontFamily);
    return CanvasStyle(
      structure: style.structure,
      colorSchemeId: validScheme ? style.colorSchemeId : 'colorful',
      globalFontFamily: validFont ? style.globalFontFamily : 'default',
      showGrid: style.showGrid,
      compactLayout: style.compactLayout,
    );
  }

  static String _encodeDefaultCanvasStyle(CanvasStyle style) {
    final normalized = _sanitizeDefaultCanvasStyle(style);
    return jsonEncode(<String, dynamic>{
      'structure': normalized.structure.name,
      'colorSchemeId': normalized.colorSchemeId,
      'globalFontFamily': normalized.globalFontFamily,
      'showGrid': normalized.showGrid,
      'compactLayout': normalized.compactLayout,
    });
  }

  static CanvasStyle _decodeDefaultCanvasStyle(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const CanvasStyle();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const CanvasStyle();

      MapStructure structure = MapStructure.logicRight;
      final rawStructure = decoded['structure'];
      if (rawStructure is String) {
        for (final value in MapStructure.values) {
          if (value.name == rawStructure) {
            structure = value;
            break;
          }
        }
      }

      String colorSchemeId = 'colorful';
      final rawScheme = decoded['colorSchemeId'];
      if (rawScheme is String &&
          NodePalette.colorSchemes.any((s) => s.id == rawScheme)) {
        colorSchemeId = rawScheme;
      }

      final rawFont = decoded['globalFontFamily'];
      final globalFontFamily = rawFont is String &&
              CanvasStyle.globalFontFamilies.contains(rawFont)
          ? rawFont
          : 'default';

      final rawShowGrid = decoded['showGrid'];
      final showGrid = rawShowGrid is bool ? rawShowGrid : true;

      final rawCompactLayout = decoded['compactLayout'];
      final compactLayout = rawCompactLayout is bool ? rawCompactLayout : false;

      return CanvasStyle(
        structure: structure,
        colorSchemeId: colorSchemeId,
        globalFontFamily: globalFontFamily,
        showGrid: showGrid,
        compactLayout: compactLayout,
      );
    } catch (_) {
      return const CanvasStyle();
    }
  }

  void setDefaultCanvasStyle(CanvasStyle style) {
    final normalized = _sanitizeDefaultCanvasStyle(style);
    if (_defaultCanvasStyle == normalized) return;
    _defaultCanvasStyle = normalized;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void updateDefaultCanvasStyle(
    CanvasStyle Function(CanvasStyle current) updater,
  ) {
    setDefaultCanvasStyle(updater(_defaultCanvasStyle));
  }

  bool saveActiveCanvasStyleAsDefault() {
    final active = _activeProject;
    if (active == null) return false;
    setDefaultCanvasStyle(active.canvasStyle);
    return true;
  }

  void resetDefaultCanvasStyle() {
    setDefaultCanvasStyle(const CanvasStyle());
  }

  void setCanvasWheelMode(CanvasWheelMode mode) {
    if (_canvasWheelMode == mode) return;
    _canvasWheelMode = mode;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setCanvasBlankDoubleClickAction(CanvasBlankDoubleClickAction action) {
    if (_canvasBlankDoubleClickAction == action) return;
    _canvasBlankDoubleClickAction = action;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }

  void setTrayKeepAliveEnabled(bool enabled) {
    if (_trayKeepAliveEnabled == enabled) return;
    _trayKeepAliveEnabled = enabled;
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
    _surfaceStyle = SurfaceStyle.expressive;
    _tactileMotionEnabled = true;
    _aiCanvasEffectsEnabled = true;
    _singleCharTypeToEditEnabled = true;
    _defaultCanvasStyle = const CanvasStyle();
    _startupView = StartupViewMode.lastProject;
    _canvasWheelMode = CanvasWheelMode.zoom;
    _canvasBlankDoubleClickAction =
        CanvasBlankDoubleClickAction.createFloatingNode;
    _density = AetherDensity.standard;
    _accentSeed = MindMapController._defaultAccentSeed;
    _uiScale = 1.0;
    uiScaleListenable.value = 1.0;
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }
}
