part of 'mind_map_controller.dart';

/// 外观、光影、整体缩放与本机偏好设置持久化。
extension MindMapControllerAppearance on MindMapController {
  Future<void> _loadAppearancePrefs() async {
    if (!persistAppearance) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final themeIdx = prefs.getInt(MindMapController._prefThemeMode);
      if (themeIdx != null &&
          themeIdx >= 0 &&
          themeIdx < ThemeMode.values.length) {
        themeMode = ThemeMode.values[themeIdx];
      }
      _surfaceLightingEnabled =
          prefs.getBool(MindMapController._prefSurfaceLighting) ?? true;
      final finishIdx = prefs.getInt(MindMapController._prefSurfaceFinish);
      if (finishIdx != null &&
          finishIdx >= 0 &&
          finishIdx < AetherFinish.values.length) {
        _surfaceFinish = AetherFinish.values[finishIdx];
      }
      _tactileMotionEnabled =
          prefs.getBool(MindMapController._prefTactileMotion) ?? true;
      _aiCanvasEffectsEnabled =
          prefs.getBool(MindMapController._prefAiCanvasEffects) ?? true;
      _surfaceTuning.value = SurfaceTuning.decode(prefs.get(SurfaceTuning.key));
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
      await _loadAndMigrateAiSecrets(
        prefs,
        rawAiConfigV2: rawAiConfigV2,
        hasLegacyApiKeyPref: hasLegacyApiKeyPref,
      );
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
      await _loadAndMigrateGitHubSecret(
        prefs,
        rawGitHubSyncConfig: rawGitHubSyncConfig,
      );
      _onboardingCompleted =
          prefs.getBool(MindMapController._prefOnboardingCompleted) ?? false;
      final savedNotePreview =
          prefs.getBool(MindMapController._prefInspectorNotePreview) ?? false;
      final notePreviewChanged = savedNotePreview != _inspectorNotePreview;
      _inspectorNotePreview = savedNotePreview;
      final rawShareHistory =
          prefs.getString(MindMapController._prefShareLinkHistory);
      _shareLinkRecords = ShareLinkRecord.decodeList(rawShareHistory);
      await _loadAndMigrateShareSecrets(
        prefs,
        rawShareHistory: rawShareHistory,
      );
      _syncAuditLog = SyncAuditEntry.decodeList(
        prefs.getString(MindMapController._prefGitHubSyncAudit),
      );
      _bumpAppearanceRevision();
      if (notePreviewChanged) _safeNotify();
    } catch (_) {
      // 忽略偏好读取异常，回退默认外观设置。
    }
  }

  Future<String?> _safeCredentialRead(String key) async {
    try {
      return await _credentialStore.read(key);
    } catch (_) {
      return null;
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

  Future<void> _loadAndMigrateAiSecrets(
    SharedPreferences prefs, {
    required String? rawAiConfigV2,
    required bool hasLegacyApiKeyPref,
  }) async {
    final storedKeys = _decodeStringMap(
      await _safeCredentialRead(MindMapController._secretAiApiKeys),
    );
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

    var persisted = true;
    if (hasLegacySecretsToPersist) {
      persisted = await _safeCredentialWrite(
        MindMapController._secretAiApiKeys,
        jsonEncode(mergedKeys),
      );
    }
    if (!persisted) return;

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
  }

  Future<void> _loadAndMigrateGitHubSecret(
    SharedPreferences prefs, {
    required String? rawGitHubSyncConfig,
  }) async {
    final legacyToken = _githubSyncConfig.token.trim();
    final storedToken =
        (await _safeCredentialRead(MindMapController._secretGitHubToken))
                ?.trim() ??
            '';
    final effectiveToken = storedToken.isNotEmpty ? storedToken : legacyToken;
    if (effectiveToken != _githubSyncConfig.token) {
      _githubSyncConfig = _githubSyncConfig.copyWith(token: effectiveToken);
    }

    var persisted = true;
    if (legacyToken.isNotEmpty && storedToken.isEmpty) {
      persisted = await _safeCredentialWrite(
        MindMapController._secretGitHubToken,
        legacyToken,
      );
    }
    if (!persisted) return;

    if (_rawGitHubConfigContainsToken(rawGitHubSyncConfig)) {
      await prefs.setString(
        MindMapController._prefGitHubSyncConfig,
        _githubSyncConfig.encodeJson(),
      );
    }
  }

  Future<void> _loadAndMigrateShareSecrets(
    SharedPreferences prefs, {
    required String? rawShareHistory,
  }) async {
    final storedShareTokens = <String, String>{};
    final storedFileTokens = <String, String>{};
    final rawSecret = await _safeCredentialRead(
      MindMapController._secretShareDeleteTokens,
    );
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

    var persisted = true;
    if (hasLegacySecretsToPersist) {
      persisted = await _safeCredentialWrite(
        MindMapController._secretShareDeleteTokens,
        jsonEncode(<String, dynamic>{
          'shares': mergedShareTokens,
          'files': mergedFileTokens,
        }),
      );
    }
    if (!persisted) return;

    if (_rawShareHistoryContainsDeleteToken(rawShareHistory)) {
      await prefs.setString(
        MindMapController._prefShareLinkHistory,
        ShareLinkRecord.encodeList(_shareLinkRecords),
      );
    }
  }

  Future<void> _saveSecretsToCredentialStore(SharedPreferences? prefs) async {
    final aiKeys = <String, String>{};
    for (final profile in _aiConfig.resolvedProviders) {
      final key = profile.apiKey.trim();
      if (key.isNotEmpty) {
        aiKeys[profile.id] = key;
      }
    }
    final aiSaved = aiKeys.isEmpty
        ? await _safeCredentialDelete(MindMapController._secretAiApiKeys)
        : await _safeCredentialWrite(
            MindMapController._secretAiApiKeys,
            jsonEncode(aiKeys),
          );
    if (aiSaved &&
        prefs != null &&
        prefs.containsKey(MindMapController._prefAiApiKey)) {
      try {
        await prefs.remove(MindMapController._prefAiApiKey);
      } catch (_) {}
    }

    final ghToken = _githubSyncConfig.token.trim();
    if (ghToken.isEmpty) {
      await _safeCredentialDelete(MindMapController._secretGitHubToken);
    } else {
      await _safeCredentialWrite(
        MindMapController._secretGitHubToken,
        ghToken,
      );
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
    if (shareTokens.isEmpty && fileTokens.isEmpty) {
      await _safeCredentialDelete(MindMapController._secretShareDeleteTokens);
    } else {
      await _safeCredentialWrite(
        MindMapController._secretShareDeleteTokens,
        jsonEncode(<String, dynamic>{
          'shares': shareTokens,
          'files': fileTokens,
        }),
      );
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
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.setInt(MindMapController._prefThemeMode, themeMode.index);
      await prefs.setBool(
        MindMapController._prefSurfaceLighting,
        _surfaceLightingEnabled,
      );
      await prefs.setInt(
        MindMapController._prefSurfaceFinish,
        _surfaceFinish.index,
      );
      await prefs.setBool(
        MindMapController._prefTactileMotion,
        _tactileMotionEnabled,
      );
      await prefs.setBool(
        MindMapController._prefAiCanvasEffects,
        _aiCanvasEffectsEnabled,
      );
      await prefs.setInt(MindMapController._prefDensity, _density.index);
      await prefs.setInt(
        MindMapController._prefAccentSeed,
        _accentSeed.toARGB32(),
      );
      await prefs.setDouble(MindMapController._prefUiScale, _uiScale);
      await prefs.setString(
        MindMapController._prefAiConfigV2,
        jsonEncode(_aiConfig.toJson()),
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
      await prefs.setBool(MindMapController._prefMcpEnabled, _mcpEnabled);
      await prefs.setInt(MindMapController._prefMcpPort, _mcpPort);
      await prefs.setString(
        MindMapController._prefCustomTemplates,
        NodeTemplate.encodeCustomList(_customTemplates),
      );
      await prefs.setString(
        MindMapController._prefGitHubSyncConfig,
        _githubSyncConfig.encodeJson(),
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
        MindMapController._prefShareLinkHistory,
        ShareLinkRecord.encodeList(_shareLinkRecords),
      );
      await prefs.setString(
        MindMapController._prefGitHubSyncAudit,
        SyncAuditEntry.encodeList(_syncAuditLog),
      );
    } catch (_) {
      // 忽略偏好写入异常，不影响导图主流程。
    }
    await _saveSecretsToCredentialStore(prefs);
  }

  void setInspectorNotePreview(bool preview) {
    if (_inspectorNotePreview == preview) return;
    _inspectorNotePreview = preview;
    _safeNotify();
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

  void setSurfaceTuning(SurfaceTuning value) {
    _surfaceTuning.value = value;
    if (!persistAppearance) return;
    // 连续拖动只合并写入光影配置，不重写其余偏好。
    _surfaceSaveTimer?.cancel();
    _surfaceSaveTimer = Timer(const Duration(milliseconds: 260), () {
      unawaited(_saveSurfaceTuning());
    });
  }

  Future<void> _saveSurfaceTuning() async {
    final snapshot = _surfaceTuning.value.encode();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(SurfaceTuning.key, snapshot);
    } catch (_) {
      // 与其他外观偏好一致，写入失败仍保留本次会话的设置。
    }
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
    _aiCanvasEffectsEnabled = true;
    _density = AetherDensity.standard;
    _accentSeed = MindMapController._defaultAccentSeed;
    _uiScale = 1.0;
    uiScaleListenable.value = 1.0;
    setSurfaceTuning(SurfaceTuning.defaults);
    _bumpAppearanceRevision();
    _safeNotify();
    _scheduleAppearanceSave();
  }
}
