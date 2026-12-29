import 'dart:convert';
import 'dart:io';

import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/share_link_record.dart';
import 'package:exmind/services/credential_store.dart';
import 'package:exmind/services/share_relay_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveProject(MindMapProject project) async {
    _projects[project.id] = project;
  }

  @override
  Future<void> deleteProject(String projectId) async {
    _projects.remove(projectId);
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}


  final Map<String, SavedDeliverableReport> _reports =
      <String, SavedDeliverableReport>{};

  @override
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final list = _reports.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    _reports[report.id] = report;
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    _reports.remove(reportId);
  }

  @override
  Future<String> getStorageDescription() async => 'memory-test';
}

class _ThrowingCredentialStore implements CredentialStore {
  _ThrowingCredentialStore({
    this.failRead = false,
    this.failWrite = false,
    this.failDelete = false,
  });

  bool failRead;
  bool failWrite;
  bool failDelete;
  @override
  bool get isEphemeral => false;
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async {
    if (failRead) throw Exception('simulated keystore read error');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (failWrite) throw Exception('simulated keystore write error');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    if (failDelete) throw Exception('simulated keystore delete error');
    values.remove(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Model serialization omits secrets by default', () {
    test('GitHubSyncConfig.toJson omits token by default', () {
      const cfg = GitHubSyncConfig(
        enabled: true,
        owner: 'octocat',
        repo: 'exmind-vault',
        token: 'ghp_super_secret_token',
        authMethod: 'pat',
      );
      final json = cfg.toJson();
      expect(json.containsKey('token'), isFalse);
      expect(cfg.encodeJson(), isNot(contains('ghp_super_secret_token')));
      expect(cfg.toJson(includeSecrets: true)['token'], 'ghp_super_secret_token');
    });

    test('AiConfig.toJson and AiProviderProfile.toJson omit apiKey by default',
        () {
      const profile = AiProviderProfile(
        id: 'p_openai',
        name: 'OpenAI',
        baseUrl: 'https://api.openai.com/v1',
        apiKey: 'sk-openai-secret',
        models: <AiModelEntry>[AiModelEntry(id: 'gpt-4o-mini')],
      );
      final config = const AiConfig(apiKey: 'sk-deepseek-secret')
          .upsertProvider(profile, activate: true);

      final profileJson = profile.toJson();
      expect(profileJson.containsKey('apiKey'), isFalse);

      final configJson = config.toJson();
      expect(configJson.containsKey('apiKey'), isFalse);
      final encoded = jsonEncode(configJson);
      expect(encoded, isNot(contains('sk-openai-secret')));
      expect(encoded, isNot(contains('sk-deepseek-secret')));
    });

    test('ShareLinkRecord and ShareUploadedFileRecord omit deleteToken by default',
        () {
      final now = DateTime(2026, 12, 28, 12, 0);
      final rec = ShareLinkRecord(
        id: 'share_01',
        kind: ShareLinkKind.mindMap,
        url: 'https://exmind.hljup.cn/?share=share_01',
        title: 'Secret Test',
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 24)),
        sizeBytes: 1024,
        deleteToken: 'share_del_secret_01',
        uploadedFiles: const <ShareUploadedFileRecord>[
          ShareUploadedFileRecord(
            fileId: 'file_01',
            fileName: 'doc.pdf',
            deleteToken: 'file_del_secret_01',
          ),
        ],
      );
      final encoded = ShareLinkRecord.encodeList(<ShareLinkRecord>[rec]);
      expect(encoded, isNot(contains('deleteToken')));
      expect(encoded, isNot(contains('share_del_secret_01')));
      expect(encoded, isNot(contains('file_del_secret_01')));

      // Metadata (including uploadedFiles) survives round-trip without secrets.
      final decoded = ShareLinkRecord.decodeList(encoded);
      expect(decoded, hasLength(1));
      expect(decoded.first.deleteToken, isNull);
      expect(decoded.first.uploadedFiles, hasLength(1));
      expect(decoded.first.uploadedFiles.first.fileId, 'file_01');
      expect(decoded.first.uploadedFiles.first.deleteToken, '');
    });
  });

  group('MindMapController secure credential persistence & migration', () {
    test(
        'saving GitHubSyncConfig, AiConfig, and ShareLinkRecord writes zero secrets to SharedPreferences and round-trips via CredentialStore',
        () async {
      final storage = _MemStorage();
      final credStore = InMemoryCredentialStore();
      final ctrl = MindMapController(
        storage: storage,
        credentialStore: credStore,
        persistAppearance: true,
      );
      await ctrl.initialize();

      // Configure AI with multiple providers & keys
      ctrl.updateAiConfig(
        const AiConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-deepseek-live-111',
          model: 'deepseek-chat',
        ).upsertProvider(
          const AiProviderProfile(
            id: 'p_openai',
            name: 'OpenAI',
            baseUrl: 'https://api.openai.com/v1',
            apiKey: 'sk-openai-live-222',
            models: <AiModelEntry>[AiModelEntry(id: 'gpt-4o-mini')],
          ),
          activate: true,
        ),
      );

      // Configure GitHub Sync with PAT token
      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'octocat',
          repo: 'exmind-vault',
          token: 'ghp_live_token_333',
          authMethod: 'pat',
        ),
      );

      // Record a share link with deleteToken and uploaded file deleteToken
      final now = DateTime.now();
      ctrl.recordCreatedShareLink(
        CreatedShareResult(
          shareId: 'share_live_1',
          shareUrl: 'https://relay.example/?share=share_live_1',
          title: '架构图',
          createdAt: now,
          expiresAt: now.add(const Duration(hours: 72)),
          deleteToken: 'share_delete_secret_444',
          sizeBytes: 2048,
          uploadedFiles: <UploadedShareFileResult>[
            UploadedShareFileResult(
              fileId: 'file_live_1',
              fileName: 'spec.pdf',
              mimeType: 'application/pdf',
              sizeBytes: 512,
              viewUrl: 'https://relay.example/api/share/files/file_live_1',
              downloadUrl:
                  'https://relay.example/api/share/files/file_live_1?download=1',
              deleteToken: 'file_delete_secret_555',
              createdAt: now,
              expiresAt: now.add(const Duration(hours: 72)),
            ),
          ],
        ),
      );

      // Flush debounced appearance save
      await ctrl.flushSave();
      ctrl.dispose();

      // Assert SharedPreferences contains ZERO secret values and no exmind.ai.apiKey
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('exmind.ai.apiKey'), isFalse);
      final allPrefsDump = jsonEncode(<String, Object?>{
        for (final k in prefs.getKeys()) k: prefs.get(k),
      });
      expect(allPrefsDump, isNot(contains('sk-deepseek-live-111')));
      expect(allPrefsDump, isNot(contains('sk-openai-live-222')));
      expect(allPrefsDump, isNot(contains('ghp_live_token_333')));
      expect(allPrefsDump, isNot(contains('share_delete_secret_444')));
      expect(allPrefsDump, isNot(contains('file_delete_secret_555')));

      // Verify non-secret fields are still persisted in SharedPreferences
      expect(prefs.getString('exmind.ai.config_v2'), isNotNull);
      expect(prefs.getString('exmind.github.syncConfig'), contains('octocat'));
      expect(
        prefs.getString('exmind.share.linkHistory.v1'),
        contains('share_live_1'),
      );

      // Verify secrets are present in CredentialStore
      final credDump = jsonEncode(credStore.snapshot);
      expect(credDump, contains('sk-deepseek-live-111'));
      expect(credDump, contains('sk-openai-live-222'));
      expect(credDump, contains('ghp_live_token_333'));
      expect(credDump, contains('share_delete_secret_444'));
      expect(credDump, contains('file_delete_secret_555'));

      // Reload a fresh controller with the same SharedPreferences & CredentialStore
      final reloaded = MindMapController(
        storage: storage,
        credentialStore: credStore,
        persistAppearance: true,
      );
      addTearDown(reloaded.dispose);
      await reloaded.initialize();

      expect(reloaded.aiConfig.activeProvider.id, 'p_openai');
      expect(reloaded.aiConfig.apiKey, 'sk-openai-live-222');
      final deepseekProfile = reloaded.aiConfig.resolvedProviders
          .firstWhere((p) => p.id == 'deepseek');
      expect(deepseekProfile.apiKey, 'sk-deepseek-live-111');

      expect(reloaded.githubSyncConfig.owner, 'octocat');
      expect(reloaded.githubSyncConfig.token, 'ghp_live_token_333');
      expect(reloaded.githubSyncConfig.isConfigured, isTrue);

      expect(reloaded.shareLinkRecords, hasLength(1));
      expect(
        reloaded.shareLinkRecords.first.deleteToken,
        'share_delete_secret_444',
      );
      expect(
        reloaded.shareLinkRecords.first.uploadedFiles.first.deleteToken,
        'file_delete_secret_555',
      );

      // Signing out of GitHub deletes the token from CredentialStore
      reloaded.signOutGitHubSync();
      await reloaded.flushSave();
      expect(
        await credStore.read('exmind.secret.github.token'),
        isNull,
      );
    });

    test(
        'one-time legacy migration moves plaintext SharedPreferences secrets to CredentialStore and scrubs SharedPreferences',
        () async {
      final now = DateTime.utc(2026, 12, 28, 12, 0);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.ai.apiKey': 'sk-legacy-standalone',
        'exmind.ai.config_v2': jsonEncode(<String, dynamic>{
          'baseUrl': 'https://api.openai.com/v1',
          'apiKey': 'sk-legacy-openai-v2',
          'model': 'gpt-4o-mini',
          'temperature': 0.5,
          'activeProviderId': 'p_openai',
          'activeModelId': 'gpt-4o-mini',
          'providers': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'deepseek',
              'name': 'DeepSeek',
              'baseUrl': 'https://api.deepseek.com/v1',
              'apiKey': 'sk-legacy-deepseek-v2',
              'models': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'deepseek-chat'},
              ],
            },
            <String, dynamic>{
              'id': 'p_openai',
              'name': 'OpenAI',
              'baseUrl': 'https://api.openai.com/v1',
              'apiKey': 'sk-legacy-openai-v2',
              'models': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'gpt-4o-mini'},
              ],
            },
          ],
        }),
        'exmind.github.syncConfig': jsonEncode(<String, dynamic>{
          'enabled': true,
          'owner': 'legacyuser',
          'repo': 'vault',
          'branch': 'main',
          'basePath': 'exmind-data',
          'token': 'ghp_legacy_plaintext_token',
          'authMethod': 'oauth',
        }),
        'exmind.share.linkHistory.v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'share_legacy_1',
            'kind': 'mindMap',
            'url': 'https://exmind.hljup.cn/?share=share_legacy_1',
            'title': 'Legacy Share',
            'createdAt': now.toIso8601String(),
            'expiresAt': now.add(const Duration(hours: 48)).toIso8601String(),
            'sizeBytes': 4096,
            'deleteToken': 'legacy_share_del_tok',
            'uploadedFiles': <Map<String, dynamic>>[
              <String, dynamic>{
                'fileId': 'file_legacy_1',
                'fileName': 'notes.pdf',
                'deleteToken': 'legacy_file_del_tok',
              },
            ],
          },
        ]),
      });

      final storage = _MemStorage();
      final credStore = InMemoryCredentialStore();
      final ctrl = MindMapController(
        storage: storage,
        credentialStore: credStore,
        persistAppearance: true,
      );
      await ctrl.initialize();

      // In-memory state preserved without requiring re-entry
      expect(ctrl.aiConfig.apiKey, 'sk-legacy-openai-v2');
      expect(
        ctrl.aiConfig.resolvedProviders
            .firstWhere((p) => p.id == 'deepseek')
            .apiKey,
        'sk-legacy-deepseek-v2',
      );
      expect(ctrl.githubSyncConfig.token, 'ghp_legacy_plaintext_token');
      expect(ctrl.shareLinkRecords.first.deleteToken, 'legacy_share_del_tok');
      expect(
        ctrl.shareLinkRecords.first.uploadedFiles.first.deleteToken,
        'legacy_file_del_tok',
      );
      ctrl.dispose();

      // Legacy plaintext entries scrubbed from SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('exmind.ai.apiKey'), isFalse);
      final allPrefsDump = jsonEncode(<String, Object?>{
        for (final k in prefs.getKeys()) k: prefs.get(k),
      });
      expect(allPrefsDump, isNot(contains('sk-legacy-standalone')));
      expect(allPrefsDump, isNot(contains('sk-legacy-openai-v2')));
      expect(allPrefsDump, isNot(contains('sk-legacy-deepseek-v2')));
      expect(allPrefsDump, isNot(contains('ghp_legacy_plaintext_token')));
      expect(allPrefsDump, isNot(contains('legacy_share_del_tok')));
      expect(allPrefsDump, isNot(contains('legacy_file_del_tok')));
      expect(allPrefsDump, isNot(contains('"apiKey"')));
      expect(allPrefsDump, isNot(contains('"token"')));
      expect(allPrefsDump, isNot(contains('"deleteToken"')));

      // Second launch loads everything cleanly from CredentialStore
      final secondLaunch = MindMapController(
        storage: storage,
        credentialStore: credStore,
        persistAppearance: true,
      );
      addTearDown(secondLaunch.dispose);
      await secondLaunch.initialize();

      expect(secondLaunch.aiConfig.apiKey, 'sk-legacy-openai-v2');
      expect(secondLaunch.githubSyncConfig.token, 'ghp_legacy_plaintext_token');
      expect(
        secondLaunch.shareLinkRecords.first.deleteToken,
        'legacy_share_del_tok',
      );
      expect(
        secondLaunch.shareLinkRecords.first.uploadedFiles.first.deleteToken,
        'legacy_file_del_tok',
      );
    });

    test(
        'handles CredentialStore read/write failures gracefully without crashing startup or losing non-secret appearance settings',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.appearance.themeMode': ThemeMode.dark.index,
        'exmind.appearance.uiScale': 1.25,
        'exmind.ai.baseUrl': 'https://api.openai.com/v1',
        'exmind.ai.apiKey': 'sk-keep-until-write-succeeds',
        'exmind.ai.model': 'gpt-4o-mini',
      });

      final failingStore = _ThrowingCredentialStore(
        failRead: true,
        failWrite: true,
        failDelete: true,
      );
      final ctrl = MindMapController(
        storage: _MemStorage(),
        credentialStore: failingStore,
        persistAppearance: true,
      );
      addTearDown(ctrl.dispose);

      // Should not throw on initialize even when secure storage fails
      await ctrl.initialize();
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(ctrl.uiScale, closeTo(1.25, 0.001));
      expect(ctrl.aiConfig.baseUrl, 'https://api.openai.com/v1');
      expect(ctrl.aiConfig.apiKey, 'sk-keep-until-write-succeeds');

      // Because migration write failed, legacy key is NOT prematurely deleted
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('exmind.ai.apiKey'), 'sk-keep-until-write-succeeds');

      // Changing non-secret appearance setting still persists to SharedPreferences
      ctrl.setUiScale(1.10);
      await ctrl.flushSave();
      expect(prefs.getDouble('exmind.appearance.uiScale'), closeTo(1.10, 0.001));
      expect(prefs.getString('exmind.ai.apiKey'), 'sk-keep-until-write-succeeds');
      expect(ctrl.credentialStorageWarning, isNotNull);
    });

    test(
        'primary JSON keys (ai.config_v2, github.syncConfig, share.linkHistory.v1) are NOT wiped when CredentialStore write fails and appearance prefs are saved',
        () async {
      final now = DateTime.utc(2026, 12, 28, 12, 0);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.appearance.themeMode': ThemeMode.dark.index,
        'exmind.appearance.uiScale': 1.0,
        'exmind.ai.apiKey': 'sk-keep-standalone',
        'exmind.ai.config_v2': jsonEncode(<String, dynamic>{
          'baseUrl': 'https://api.openai.com/v1',
          'apiKey': 'sk-keep-openai-v2',
          'model': 'gpt-4o-mini',
          'temperature': 0.5,
          'activeProviderId': 'p_openai',
          'activeModelId': 'gpt-4o-mini',
          'providers': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'deepseek',
              'name': 'DeepSeek',
              'baseUrl': 'https://api.deepseek.com/v1',
              'apiKey': 'sk-keep-deepseek-v2',
              'models': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'deepseek-chat'},
              ],
            },
            <String, dynamic>{
              'id': 'p_openai',
              'name': 'OpenAI',
              'baseUrl': 'https://api.openai.com/v1',
              'apiKey': 'sk-keep-openai-v2',
              'models': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'gpt-4o-mini'},
              ],
            },
          ],
        }),
        'exmind.github.syncConfig': jsonEncode(<String, dynamic>{
          'enabled': true,
          'owner': 'octocat',
          'repo': 'vault',
          'branch': 'main',
          'basePath': 'exmind-data',
          'token': 'ghp_keep_on_write_failure',
          'authMethod': 'pat',
        }),
        'exmind.share.linkHistory.v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'share_keep_1',
            'kind': 'mindMap',
            'url': 'https://exmind.hljup.cn/?share=share_keep_1',
            'title': 'Protected Share',
            'createdAt': now.toIso8601String(),
            'expiresAt': now.add(const Duration(hours: 72)).toIso8601String(),
            'sizeBytes': 1024,
            'deleteToken': 'share_keep_del_tok',
            'uploadedFiles': <Map<String, dynamic>>[
              <String, dynamic>{
                'fileId': 'file_keep_1',
                'fileName': 'plan.pdf',
                'deleteToken': 'file_keep_del_tok',
              },
            ],
          },
        ]),
      });

      final storage = _MemStorage();
      final flakyStore = _ThrowingCredentialStore(
        failRead: true,
        failWrite: true,
        failDelete: true,
      );
      final ctrl = MindMapController(
        storage: storage,
        credentialStore: flakyStore,
        persistAppearance: true,
      );
      await ctrl.initialize();

      // Warning surfaced on migration write failure
      expect(ctrl.credentialStorageWarning, isNotNull);
      expect(ctrl.credentialWarningRevision, greaterThan(0));
      final revAfterInit = ctrl.credentialWarningRevision;

      // User changes appearance settings (scale + theme) while keystore is still broken
      ctrl.setUiScale(1.15);
      ctrl.setThemeMode(ThemeMode.light);
      await ctrl.flushSave();
      expect(ctrl.credentialWarningRevision, greaterThan(revAfterInit));
      ctrl.dispose();

      // Appearance prefs updated, while ALL plaintext secrets remain intact in SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('exmind.appearance.uiScale'), closeTo(1.15, 0.001));
      expect(prefs.getInt('exmind.appearance.themeMode'), ThemeMode.light.index);
      expect(prefs.getString('exmind.ai.apiKey'), 'sk-keep-standalone');
      expect(prefs.getString('exmind.ai.config_v2'), contains('sk-keep-openai-v2'));
      expect(prefs.getString('exmind.ai.config_v2'), contains('sk-keep-deepseek-v2'));
      expect(
        prefs.getString('exmind.github.syncConfig'),
        contains('ghp_keep_on_write_failure'),
      );
      expect(
        prefs.getString('exmind.share.linkHistory.v1'),
        contains('share_keep_del_tok'),
      );
      expect(
        prefs.getString('exmind.share.linkHistory.v1'),
        contains('file_keep_del_tok'),
      );

      // Restarting while keystore is still broken still recovers every secret
      final stillBrokenCtrl = MindMapController(
        storage: storage,
        credentialStore: flakyStore,
        persistAppearance: true,
      );
      await stillBrokenCtrl.initialize();
      expect(stillBrokenCtrl.aiConfig.apiKey, 'sk-keep-openai-v2');
      expect(
        stillBrokenCtrl.aiConfig.resolvedProviders
            .firstWhere((p) => p.id == 'deepseek')
            .apiKey,
        'sk-keep-deepseek-v2',
      );
      expect(
        stillBrokenCtrl.githubSyncConfig.token,
        'ghp_keep_on_write_failure',
      );
      expect(
        stillBrokenCtrl.shareLinkRecords.first.deleteToken,
        'share_keep_del_tok',
      );
      expect(
        stillBrokenCtrl.shareLinkRecords.first.uploadedFiles.first.deleteToken,
        'file_keep_del_tok',
      );
      stillBrokenCtrl.dispose();

      // Once keystore recovers, next launch migrates cleanly and scrubs SharedPreferences
      flakyStore
        ..failRead = false
        ..failWrite = false
        ..failDelete = false;
      final recoveredCtrl = MindMapController(
        storage: storage,
        credentialStore: flakyStore,
        persistAppearance: true,
      );
      addTearDown(recoveredCtrl.dispose);
      await recoveredCtrl.initialize();

      expect(recoveredCtrl.credentialStorageWarning, isNull);
      expect(recoveredCtrl.aiConfig.apiKey, 'sk-keep-openai-v2');
      expect(
        recoveredCtrl.githubSyncConfig.token,
        'ghp_keep_on_write_failure',
      );
      expect(
        recoveredCtrl.shareLinkRecords.first.deleteToken,
        'share_keep_del_tok',
      );
      expect(prefs.containsKey('exmind.ai.apiKey'), isFalse);
      final dumpAfterRecovery = jsonEncode(<String, Object?>{
        for (final k in prefs.getKeys()) k: prefs.get(k),
      });
      expect(dumpAfterRecovery, isNot(contains('sk-keep-openai-v2')));
      expect(dumpAfterRecovery, isNot(contains('sk-keep-deepseek-v2')));
      expect(dumpAfterRecovery, isNot(contains('ghp_keep_on_write_failure')));
      expect(dumpAfterRecovery, isNot(contains('share_keep_del_tok')));
      expect(dumpAfterRecovery, isNot(contains('file_keep_del_tok')));
    });

    test(
        'Web ephemeral CredentialStore preserves existing SharedPreferences secrets by default and only migrates to session store when explicitly opted in',
        () async {
      final now = DateTime.utc(2026, 12, 28, 12, 0);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.ai.config_v2': jsonEncode(<String, dynamic>{
          'baseUrl': 'https://api.deepseek.com/v1',
          'apiKey': 'sk-web-existing-key',
          'model': 'deepseek-chat',
          'temperature': 0.5,
          'activeProviderId': 'deepseek',
          'activeModelId': 'deepseek-chat',
          'providers': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'deepseek',
              'name': 'DeepSeek',
              'baseUrl': 'https://api.deepseek.com/v1',
              'apiKey': 'sk-web-existing-key',
              'models': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'deepseek-chat'},
              ],
            },
          ],
        }),
        'exmind.github.syncConfig': jsonEncode(<String, dynamic>{
          'enabled': true,
          'owner': 'webuser',
          'repo': 'vault',
          'token': 'ghp_web_persistent_token',
          'authMethod': 'oauth',
        }),
        'exmind.share.linkHistory.v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'share_web_1',
            'kind': 'mindMap',
            'url': 'https://exmind.hljup.cn/?share=share_web_1',
            'title': 'Web Share',
            'createdAt': now.toIso8601String(),
            'expiresAt': now.add(const Duration(hours: 72)).toIso8601String(),
            'sizeBytes': 512,
            'deleteToken': 'web_share_del_tok',
          },
        ]),
      });

      final storage = _MemStorage();
      final ephemeralStore = InMemoryCredentialStore(null, true);
      final ctrl = MindMapController(
        storage: storage,
        credentialStore: ephemeralStore,
        persistAppearance: true,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      // Default Web behavior: preserves existing localStorage persistence across tab closes
      expect(ctrl.usesEphemeralCredentialStore, isTrue);
      expect(ctrl.webEphemeralCredentials, isFalse);
      expect(ctrl.aiConfig.apiKey, 'sk-web-existing-key');
      expect(ctrl.githubSyncConfig.token, 'ghp_web_persistent_token');
      expect(ctrl.shareLinkRecords.first.deleteToken, 'web_share_del_tok');
      expect(ephemeralStore.snapshot, isEmpty);

      // Saving appearance prefs still preserves Web credentials in SharedPreferences
      ctrl.setUiScale(1.20);
      await ctrl.flushSave();
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('exmind.ai.config_v2'),
        contains('sk-web-existing-key'),
      );
      expect(
        prefs.getString('exmind.github.syncConfig'),
        contains('ghp_web_persistent_token'),
      );
      expect(
        prefs.getString('exmind.share.linkHistory.v1'),
        contains('web_share_del_tok'),
      );

      // Explicitly opting into ephemeral session mode moves secrets to session store & scrubs prefs
      ctrl.setWebEphemeralCredentials(true);
      await ctrl.flushSave();
      expect(ctrl.webEphemeralCredentials, isTrue);
      final scrubbedDump = jsonEncode(<String, Object?>{
        for (final k in prefs.getKeys()) k: prefs.get(k),
      });
      expect(scrubbedDump, isNot(contains('sk-web-existing-key')));
      expect(scrubbedDump, isNot(contains('ghp_web_persistent_token')));
      expect(scrubbedDump, isNot(contains('web_share_del_tok')));
      final sessionDump = jsonEncode(ephemeralStore.snapshot);
      expect(sessionDump, contains('sk-web-existing-key'));
      expect(sessionDump, contains('ghp_web_persistent_token'));
      expect(sessionDump, contains('web_share_del_tok'));

      // Explicitly opting back out restores persistent storage & cleans up ephemeral store
      ctrl.setWebEphemeralCredentials(false);
      await ctrl.flushSave();
      expect(ctrl.webEphemeralCredentials, isFalse);
      expect(
        prefs.getString('exmind.github.syncConfig'),
        contains('ghp_web_persistent_token'),
      );
      expect(ephemeralStore.snapshot, isEmpty);
    });

    test(
        'calling setThemeMode and flushSave before initialize completes waits for load and does not wipe legacy plaintext secrets',
        () async {
      final now = DateTime.utc(2026, 12, 28, 12, 0);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.appearance.themeMode': ThemeMode.light.index,
        'exmind.ai.apiKey': 'sk-race-standalone',
        'exmind.ai.config_v2': jsonEncode(<String, dynamic>{
          'baseUrl': 'https://api.openai.com/v1',
          'apiKey': 'sk-race-openai-v2',
          'model': 'gpt-4o-mini',
          'temperature': 0.5,
          'activeProviderId': 'p_openai',
          'activeModelId': 'gpt-4o-mini',
          'providers': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'p_openai',
              'name': 'OpenAI',
              'baseUrl': 'https://api.openai.com/v1',
              'apiKey': 'sk-race-openai-v2',
              'models': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'gpt-4o-mini'},
              ],
            },
          ],
        }),
        'exmind.github.syncConfig': jsonEncode(<String, dynamic>{
          'enabled': true,
          'owner': 'octocat',
          'repo': 'vault',
          'branch': 'main',
          'basePath': 'exmind-data',
          'token': 'ghp_race_token',
          'authMethod': 'pat',
        }),
        'exmind.share.linkHistory.v1': jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'share_race_1',
            'kind': 'mindMap',
            'url': 'https://exmind.hljup.cn/?share=share_race_1',
            'title': 'Race Share',
            'createdAt': now.toIso8601String(),
            'expiresAt': now.add(const Duration(hours: 72)).toIso8601String(),
            'sizeBytes': 512,
            'deleteToken': 'race_share_del_tok',
          },
        ]),
      });

      final storage = _MemStorage();
      final credStore = InMemoryCredentialStore();
      final ctrl = MindMapController(
        storage: storage,
        credentialStore: credStore,
        persistAppearance: true,
      );
      addTearDown(ctrl.dispose);

      // Kick off initialize() without awaiting, then immediately mutate appearance & flushSave.
      final initFuture = ctrl.initialize();
      ctrl.setThemeMode(ThemeMode.dark);
      await ctrl.flushSave();
      await initFuture;

      expect(ctrl.aiConfig.apiKey, 'sk-race-openai-v2');
      expect(ctrl.githubSyncConfig.token, 'ghp_race_token');
      expect(ctrl.shareLinkRecords.first.deleteToken, 'race_share_del_tok');

      final credDump = jsonEncode(credStore.snapshot);
      expect(credDump, contains('sk-race-openai-v2'));
      expect(credDump, contains('ghp_race_token'));
      expect(credDump, contains('race_share_del_tok'));
    });

    test(
        'CredentialStore read throwing on startup prevents unrelated saves from deleting or overwriting stored secrets and surfaces warning',
        () async {
      final credStore = _ThrowingCredentialStore(
        failRead: true,
        failWrite: false,
        failDelete: false,
      );
      credStore.values['exmind.secret.ai.apiKeys'] = jsonEncode(
        <String, String>{'deepseek': 'sk-existing-keystore-secret'},
      );
      credStore.values['exmind.secret.github.token'] =
          'ghp_existing_keystore_token';
      credStore.values['exmind.secret.share.deleteTokens'] = jsonEncode(
        <String, dynamic>{
          'shares': <String, String>{'s1': 'del_existing_share'},
          'files': <String, String>{},
        },
      );

      final ctrl = MindMapController(
        storage: _MemStorage(),
        credentialStore: credStore,
        persistAppearance: true,
      );
      addTearDown(ctrl.dispose);

      await ctrl.initialize();
      expect(ctrl.credentialStorageWarning, isNotNull);
      expect(ctrl.credentialStorageWarning, contains('读取失败'));

      // Unrelated appearance change while write/delete DO NOT throw must NOT wipe keystore.
      ctrl.setUiScale(1.25);
      await ctrl.flushSave();

      expect(
        credStore.values['exmind.secret.ai.apiKeys'],
        contains('sk-existing-keystore-secret'),
      );
      expect(
        credStore.values['exmind.secret.github.token'],
        'ghp_existing_keystore_token',
      );
      expect(
        credStore.values['exmind.secret.share.deleteTokens'],
        contains('del_existing_share'),
      );
      expect(ctrl.credentialStorageWarning, isNotNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('exmind.appearance.uiScale'), closeTo(1.25, 0.001));
    });
  });

  group('Android backup hardening', () {
    test('AndroidManifest.xml explicitly sets android:allowBackup="false"', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
    });
  });
}
