import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/github_oauth_helper.dart';
import '../../services/github_sync_service.dart';
import '../../state/mind_map_controller.dart';
import '../github_auth_dialog.dart';
import '../sync_conflict_audit_dialog.dart';
import '../workbench_chrome.dart';
import 'settings_shared.dart';

/// 同步与备份设置分区：明确区分 GitHub 云端同步与本地历史快照 / .zip 备份工具。
class SyncBackupSettingsSection extends StatefulWidget {
  const SyncBackupSettingsSection({
    super.key,
    required this.controller,
    required this.isDark,
    required this.compact,
    this.onOpenProjectHistory,
    this.onExportWorkspaceBackup,
    this.onRestoreWorkspaceBackup,
  });

  final MindMapController controller;
  final bool isDark;
  final bool compact;
  final VoidCallback? onOpenProjectHistory;
  final VoidCallback? onExportWorkspaceBackup;
  final VoidCallback? onRestoreWorkspaceBackup;

  @override
  State<SyncBackupSettingsSection> createState() =>
      _SyncBackupSettingsSectionState();
}

class _SyncBackupSettingsSectionState extends State<SyncBackupSettingsSection> {
  bool _testingGitHub = false;
  String? _githubTestResult;
  bool _githubTestSuccess = false;
  late bool _ghManualConfigExpanded;

  late final TextEditingController _ghOwnerField;
  late final TextEditingController _ghRepoField;
  late final TextEditingController _ghBranchField;
  late final TextEditingController _ghBasePathField;
  late final TextEditingController _ghTokenField;

  @override
  void initState() {
    super.initState();
    final gh = widget.controller.githubSyncConfig;
    _ghManualConfigExpanded = !(gh.hasAccount && gh.authMethod == 'oauth');
    _ghOwnerField = TextEditingController(text: gh.owner);
    _ghRepoField = TextEditingController(text: gh.repo);
    _ghBranchField = TextEditingController(text: gh.branch);
    _ghBasePathField = TextEditingController(text: gh.basePath);
    _ghTokenField = TextEditingController(text: gh.token);
  }

  @override
  void dispose() {
    _ghOwnerField.dispose();
    _ghRepoField.dispose();
    _ghBranchField.dispose();
    _ghBasePathField.dispose();
    _ghTokenField.dispose();
    super.dispose();
  }

  void _syncGitHubConfig() {
    final cur = widget.controller.githubSyncConfig;
    widget.controller.updateGitHubSyncConfig(
      cur.copyWith(
        owner: _ghOwnerField.text.trim(),
        repo: _ghRepoField.text.trim(),
        branch: _ghBranchField.text.trim().isEmpty
            ? 'main'
            : _ghBranchField.text.trim(),
        basePath: _ghBasePathField.text.trim(),
        token: _ghTokenField.text.trim(),
      ),
    );
  }

  Future<void> _runGitHubConnectionTest(BuildContext toastCtx) async {
    if (_testingGitHub) return;
    _syncGitHubConfig();
    setState(() {
      _testingGitHub = true;
      _githubTestResult = null;
    });
    try {
      final msg = await widget.controller.testGitHubSyncConnection();
      if (!mounted) return;
      setState(() {
        _githubTestSuccess = true;
        _githubTestResult = msg;
      });
      if (toastCtx.mounted) {
        showSettingsToast(toastCtx, msg, tone: AetherFeedbackTone.success);
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      setState(() {
        _githubTestSuccess = false;
        _githubTestResult = msg;
      });
      if (toastCtx.mounted) {
        showSettingsToast(toastCtx, msg, tone: AetherFeedbackTone.danger);
      }
    } finally {
      if (mounted) setState(() => _testingGitHub = false);
    }
  }

  void _refreshGitHubFieldsFromConfig() {
    final gh = widget.controller.githubSyncConfig;
    _ghOwnerField.text = gh.owner;
    _ghRepoField.text = gh.repo;
    _ghBranchField.text = gh.branch;
    _ghBasePathField.text = gh.basePath;
    _ghTokenField.text = gh.token;
  }

  Future<void> _openGitHubAuthFromSettings(BuildContext toastCtx) async {
    final summary = await showGitHubAuthDialog(
      context,
      controller: widget.controller,
    );
    if (!mounted || summary == null) return;
    _refreshGitHubFieldsFromConfig();
    final updatedGh = widget.controller.githubSyncConfig;
    setState(() {
      if (updatedGh.hasAccount && updatedGh.authMethod == 'oauth') {
        _ghManualConfigExpanded = false;
      }
      _githubTestSuccess = true;
      _githubTestResult = summary.repoCreated
          ? '已登录 @${summary.accountLogin} 并自动创建私有库 ${summary.repoFullName}'
          : '已登录 @${summary.accountLogin} 并连接 ${summary.repoFullName}';
    });
    if (toastCtx.mounted) {
      showSettingsToast(
        toastCtx,
        summary.initialSyncMessage,
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Widget _buildBackupSubsection(AetherColorPalette colors) {
    return Column(
      key: const ValueKey('settings_section_local_backup'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildSettingsSubSectionLabel('本地备份与历史快照', colors),
        buildSettingsSectionCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '本地快照与整库导出',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              AetherListItem(
                title: '项目历史快照',
                leading: const AetherIcon(AetherIcons.history),
                onPressed: widget.onOpenProjectHistory,
              ),
              AetherListItem(
                title: '导出整库备份 (.zip)',
                leading: const AetherIcon(AetherIcons.download),
                onPressed: widget.onExportWorkspaceBackup,
              ),
              AetherListItem(
                title: '恢复整库备份 (.zip)',
                leading: const AetherIcon(AetherIcons.upload),
                onPressed: widget.onRestoreWorkspaceBackup,
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final isDark = widget.isDark;
    final compact = widget.compact;

    final gh = ctrl.githubSyncConfig;
    final positive = settingsMutedPositiveColor(isDark);
    final conflict = ctrl.pendingSyncConflict;

    final ownerField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSettingsFieldLabel('仓库所有者 (Owner)', colors),
        const SizedBox(height: 6),
        AetherTextField(
          key: const ValueKey('gh_owner_input'),
          controller: _ghOwnerField,
          hintText: '例如 Zsdhak1',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );
    final repoField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSettingsFieldLabel('私有仓库名 (Repo)', colors),
        const SizedBox(height: 6),
        AetherTextField(
          key: const ValueKey('gh_repo_input'),
          controller: _ghRepoField,
          hintText: '例如 exmind-vault',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );
    final branchField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSettingsFieldLabel('分支 (Branch)', colors),
        const SizedBox(height: 6),
        AetherTextField(
          controller: _ghBranchField,
          hintText: 'main',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );
    final basePathField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSettingsFieldLabel('仓库子目录', colors),
        const SizedBox(height: 6),
        AetherTextField(
          controller: _ghBasePathField,
          hintText: 'exmind-data',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );

    return Builder(
      builder: (toastCtx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buildSettingsSubSectionLabel('GitHub 云端同步', colors),
          Column(
            key: const ValueKey('settings_section_cloud_sync'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildSettingsSectionCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AetherIcon(
                          gh.hasAccount
                              ? AetherIcons.cloudDone
                              : AetherIcons.accountCircle,
                          size: 18,
                          color: gh.hasAccount ? positive : colors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                gh.hasAccount
                                    ? '已登录 GitHub：@${gh.displayAccountLogin}'
                                    : '一键登录 GitHub 并自动创建私有同步库',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                gh.hasAccount
                                    ? '目标仓库：${gh.repoFullName}（分支 ${gh.branch} · ${switch (gh.authMethod) {
                                        'oauth' => 'OAuth 授权',
                                        'gh_cli' => 'GitHub CLI',
                                        _ => 'Access Token',
                                      }}）'
                                    : '弹出浏览器登录自己的 GitHub 账号后，程序自动检查并创建私有仓库（默认 exmind-vault）并开始同步',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AetherButton(
                          key: const ValueKey('gh_oauth_login_btn'),
                          label: gh.hasAccount
                              ? '重新登录 / 自动配置仓库'
                              : '使用 GitHub 账号登录',
                          leadingIcon: AetherIcons.login,
                          variant: gh.hasAccount
                              ? AetherButtonVariant.outlined
                              : AetherButtonVariant.filled,
                          tone: gh.hasAccount
                              ? AetherTone.neutral
                              : AetherTone.primary,
                          size: AetherControlSize.small,
                          onPressed: () =>
                              unawaited(_openGitHubAuthFromSettings(toastCtx)),
                        ),
                        if (gh.hasAccount &&
                            gh.repoWebUri != null &&
                            GitHubOAuthHelper.instance.supportsSystemBrowser)
                          AetherButton(
                            label: '在浏览器查看仓库',
                            leadingIcon: AetherIcons.openInNew,
                            variant: AetherButtonVariant.text,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: () => unawaited(
                              GitHubOAuthHelper.instance
                                  .openUrlInBrowser(gh.repoWebUri!),
                            ),
                          ),
                        if (gh.hasAccount)
                          AetherButton(
                            key: const ValueKey('gh_sign_out_btn'),
                            label: '退出登录',
                            leadingIcon: AetherIcons.logout,
                            variant: AetherButtonVariant.text,
                            tone: AetherTone.danger,
                            size: AetherControlSize.small,
                            onPressed: () {
                              ctrl.signOutGitHubSync();
                              _refreshGitHubFieldsFromConfig();
                              setState(() {
                                _githubTestResult = null;
                                _ghManualConfigExpanded = true;
                              });
                              showSettingsToast(
                                toastCtx,
                                '已退出 GitHub 云端同步账号',
                                tone: AetherFeedbackTone.info,
                              );
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AetherSettingGroup(
                children: [
                  AetherSettingRow(
                    title: '启用 GitHub 私有库同步',
                    subtitle: '所有导图以明文 JSON 同步到你自己的私有仓库，支持多台电脑无缝接力',
                    icon: AetherIcons.cloudSync,
                    trailing: AetherSwitch(
                      key: const ValueKey('github_sync_enabled_switch'),
                      value: gh.enabled,
                      onChanged: (v) {
                        _syncGitHubConfig();
                        ctrl.updateGitHubSyncConfig(
                          ctrl.githubSyncConfig.copyWith(enabled: v),
                        );
                      },
                    ),
                  ),
                  AetherSettingRow(
                    title: '保存后自动防抖推送',
                    subtitle: '每次编辑落盘 6 秒后静默合并提交；若检测到远端冲突则暂停并提示',
                    icon: AetherIcons.cloudUpload,
                    trailing: AetherSwitch(
                      key: const ValueKey('github_sync_auto_push_switch'),
                      value: gh.autoPushOnSave,
                      onChanged: !gh.enabled
                          ? null
                          : (v) {
                              _syncGitHubConfig();
                              ctrl.updateGitHubSyncConfig(
                                ctrl.githubSyncConfig
                                    .copyWith(autoPushOnSave: v),
                              );
                            },
                    ),
                  ),
                  AetherSettingRow(
                    title: '启动与切回前台时自动拉取',
                    subtitle: '打开应用、切换项目或切回前台时静默检查云端更新；本地无未推送改动时自动快进',
                    icon: AetherIcons.cloudDownload,
                    trailing: AetherSwitch(
                      key: const ValueKey('github_sync_auto_pull_switch'),
                      value: gh.autoPullOnLaunch,
                      onChanged: !gh.enabled
                          ? null
                          : (v) {
                              _syncGitHubConfig();
                              ctrl.updateGitHubSyncConfig(
                                ctrl.githubSyncConfig
                                    .copyWith(autoPullOnLaunch: v),
                              );
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AetherExpander(
                key: const ValueKey('gh_manual_config_expander'),
                title: '仓库与访问令牌 (PAT)',
                subtitle: (gh.hasAccount && gh.authMethod == 'oauth')
                    ? '已通过 OAuth 授权自动配置，展开可手动调整仓库或改用 PAT'
                    : '手动填写仓库地址、分支与 Personal Access Token',
                icon: AetherIcons.key,
                paddingSize: 16,
                expanded: _ghManualConfigExpanded,
                onChanged: (expanded) =>
                    setState(() => _ghManualConfigExpanded = expanded),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (compact) ...[
                      ownerField,
                      const SizedBox(height: 12),
                      repoField,
                      const SizedBox(height: 12),
                      branchField,
                      const SizedBox(height: 12),
                      basePathField,
                    ] else ...[
                      Row(
                        children: [
                          Expanded(child: ownerField),
                          const SizedBox(width: 12),
                          Expanded(child: repoField),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: branchField),
                          const SizedBox(width: 12),
                          Expanded(child: basePathField),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    buildSettingsFieldLabel(
                      'Personal Access Token (需具备 Contents 读写权限)',
                      colors,
                    ),
                    const SizedBox(height: 6),
                    AetherTextField(
                      key: const ValueKey('gh_token_input'),
                      controller: _ghTokenField,
                      leadingIcon: AetherIcons.key,
                      hintText: 'github_pat_... 或 ghp_...',
                      password: true,
                      textInputAction: TextInputAction.done,
                      scrollPadding: const EdgeInsets.only(bottom: 96),
                      onChanged: (_) => _syncGitHubConfig(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              buildSettingsSectionCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_githubTestResult != null) ...[
                      AetherInlineAlert(
                        tone: _githubTestSuccess
                            ? AetherFeedbackTone.success
                            : AetherFeedbackTone.danger,
                        message: _githubTestResult!,
                      ),
                      const SizedBox(height: 10),
                    ],
                    ValueListenableBuilder<bool>(
                      valueListenable: ctrl.isSyncingGitHubListenable,
                      builder: (context, isSyncing, _) {
                        final latestGh = ctrl.githubSyncConfig;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (latestGh.lastSyncMessage != null) ...[
                              const SizedBox(height: 8),
                              AetherInlineAlert(
                                tone: AetherFeedbackTone.info,
                                message: '最近同步状态：${latestGh.lastSyncMessage}',
                              ),
                            ],
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                AetherButton(
                                  key: const ValueKey('gh_test_btn'),
                                  label: _testingGitHub ? '测试中...' : '测试仓库连接',
                                  leadingIcon: AetherIcons.sync,
                                  variant: AetherButtonVariant.outlined,
                                  tone: AetherTone.neutral,
                                  size: AetherControlSize.small,
                                  onPressed: _testingGitHub
                                      ? null
                                      : () => unawaited(
                                            _runGitHubConnectionTest(toastCtx),
                                          ),
                                ),
                                AetherButton(
                                  key: const ValueKey('gh_push_btn'),
                                  label: isSyncing ? '同步中...' : '立即推送当前项目',
                                  leadingIcon: AetherIcons.cloudUpload,
                                  variant: AetherButtonVariant.tonal,
                                  size: AetherControlSize.small,
                                  onPressed: isSyncing
                                      ? null
                                      : () async {
                                          _syncGitHubConfig();
                                          final res = await ctrl
                                              .pushActiveProjectToGitHub();
                                          if (!toastCtx.mounted) return;
                                          showSettingsToast(
                                            toastCtx,
                                            res.message,
                                            tone: switch (res.outcome) {
                                              GitHubPushOutcome.synced =>
                                                AetherFeedbackTone.success,
                                              GitHubPushOutcome.conflict =>
                                                AetherFeedbackTone.warning,
                                              GitHubPushOutcome.failed =>
                                                AetherFeedbackTone.danger,
                                            },
                                          );
                                        },
                                ),
                                AetherButton(
                                  key: const ValueKey('gh_pull_btn'),
                                  label: '从 GitHub 拉取全部',
                                  leadingIcon: AetherIcons.cloudDownload,
                                  variant: AetherButtonVariant.outlined,
                                  tone: AetherTone.neutral,
                                  size: AetherControlSize.small,
                                  onPressed: isSyncing
                                      ? null
                                      : () {
                                          _syncGitHubConfig();
                                          unawaited(
                                            pullGitHubProjectsWithToast(
                                              toastCtx,
                                              ctrl,
                                            ),
                                          );
                                        },
                                ),
                                AetherButton(
                                  key: const ValueKey('gh_force_pull_btn'),
                                  label: '强制全量拉取',
                                  leadingIcon: AetherIcons.refresh,
                                  variant: AetherButtonVariant.text,
                                  tone: AetherTone.neutral,
                                  size: AetherControlSize.small,
                                  onPressed: isSyncing
                                      ? null
                                      : () {
                                          _syncGitHubConfig();
                                          unawaited(
                                            pullGitHubProjectsWithToast(
                                              toastCtx,
                                              ctrl,
                                              forceFullPull: true,
                                            ),
                                          );
                                        },
                                ),
                                AetherButton(
                                  key: const ValueKey('gh_open_audit_log_btn'),
                                  label: ctrl.hasPendingSyncConflict
                                      ? '冲突差异与审计日志'
                                      : '同步审计日志',
                                  leadingIcon: ctrl.hasPendingSyncConflict
                                      ? AetherIcons.warning
                                      : AetherIcons.history,
                                  variant: AetherButtonVariant.text,
                                  tone: ctrl.hasPendingSyncConflict
                                      ? AetherTone.warning
                                      : AetherTone.neutral,
                                  size: AetherControlSize.small,
                                  onPressed: () => unawaited(
                                    showSyncConflictAuditDialog(
                                      toastCtx,
                                      controller: ctrl,
                                      initialTab:
                                          ctrl.hasPendingSyncConflict ? 0 : 1,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (conflict != null) ...[
                const SizedBox(height: 16),
                GitHubSyncConflictBanner(
                  controller: ctrl,
                  conflict: conflict,
                  compact: compact,
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          _buildBackupSubsection(colors),
        ],
      ),
    );
  }
}
