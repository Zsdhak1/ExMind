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
      _singleCharTypeToEditEnabled =
          prefs.getBool(MindMapController._prefSingleCharTypeToEdit) ?? true;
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
      if (rawAiConfigV2 != null && rawAiConfigV2.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawAiConfigV2);
          if (decoded is Map<String, dynamic>) {
            _aiConfig = AiConfig.fromJson(decoded);
          } else {
            _loadLegacyAiConfig(prefs);
          }
        } catch (_) {
          _loadLegacyAiConfig(prefs);
        }
      } else {
        _loadLegacyAiConfig(prefs);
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
      _githubSyncConfig = GitHubSyncConfig.decodeJson(
        prefs.getString(MindMapController._prefGitHubSyncConfig),
      );
      _onboardingCompleted =
          prefs.getBool(MindMapController._prefOnboardingCompleted) ?? false;
      final savedNotePreview =
          prefs.getBool(MindMapController._prefInspectorNotePreview) ?? false;
      final notePreviewChanged = savedNotePreview != _inspectorNotePreview;
      _inspectorNotePreview = savedNotePreview;
      _shareLinkRecords = ShareLinkRecord.decodeList(
        prefs.getString(MindMapController._prefShareLinkHistory),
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
    try {
      final prefs = await SharedPreferences.getInstance();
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
      await prefs.setBool(
        MindMapController._prefSingleCharTypeToEdit,
        _singleCharTypeToEditEnabled,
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
      await prefs.setString(MindMapController._prefAiApiKey, _aiConfig.apiKey);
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

  void setSingleCharTypeToEditEnabled(bool enabled) {
    if (_singleCharTypeToEditEnabled == enabled) return;
    _singleCharTypeToEditEnabled = enabled;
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
    _singleCharTypeToEditEnabled = true;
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
