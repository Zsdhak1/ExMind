import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/github_sync_config.dart';
import '../services/github_oauth_helper.dart';
import '../services/github_sync_service.dart';
import '../state/mind_map_controller.dart';

/// 弹出 GitHub OAuth 账号登录与自动创建私有同步仓库向导弹窗。
Future<GitHubSetupSummary?> showGitHubAuthDialog(
  BuildContext context, {
  required MindMapController controller,
}) {
  return showAetherDialog<GitHubSetupSummary>(
    context: context,
    width: 470,
    header: const Row(
      children: [
        AetherIcon(AetherIcons.cloudUpload, size: 18),
        SizedBox(width: 8),
        Expanded(child: Text('登录 GitHub 并自动配置私有库')),
      ],
    ),
    builder: (_) => _GitHubAuthDialogBody(controller: controller),
  );
}

class _GitHubAuthDialogBody extends StatefulWidget {
  const _GitHubAuthDialogBody({required this.controller});

  final MindMapController controller;

  @override
  State<_GitHubAuthDialogBody> createState() => _GitHubAuthDialogBodyState();
}

class _GitHubAuthDialogBodyState extends State<_GitHubAuthDialogBody> {
  final GitHubOAuthHelper _helper = GitHubOAuthHelper.instance;
  late final TextEditingController _repoNameCtrl;
  late final TextEditingController _clientIdCtrl;
  late final TextEditingController _patCtrl;

  bool _checkingCli = true;
  bool _ghCliAvailable = false;
  bool _ghCliLoggedIn = false;

  bool _busy = false;
  String? _statusText;
  String? _errorText;

  // Device Flow / CLI Web Login 运行态
  String? _userCode;
  String? _verificationUri;
  Timer? _pollTimer;
  bool _cancelled = false;
  GhCliWebLoginSession? _cliSession;

  int _modeTab = 0; // 0: 浏览器 OAuth 登录, 1: Token 一键建库

  @override
  void initState() {
    super.initState();
    final cfg = widget.controller.githubSyncConfig;
    _repoNameCtrl = TextEditingController(
      text: cfg.repo.trim().isNotEmpty
          ? cfg.repo.trim()
          : GitHubSyncConfig.defaultRepoName,
    );
    _clientIdCtrl = TextEditingController(text: cfg.effectiveOAuthClientId);
    _patCtrl = TextEditingController(text: cfg.token);
    if (!_helper.supportsDeviceFlow) {
      _modeTab = 1;
    }
    unawaited(_probeCliStatus());
  }

  @override
  void dispose() {
    _cancelled = true;
    _pollTimer?.cancel();
    _cliSession?.cancel();
    _repoNameCtrl.dispose();
    _clientIdCtrl.dispose();
    _patCtrl.dispose();
    super.dispose();
  }

  Future<void> _probeCliStatus() async {
    if (!_helper.supportsDeviceFlow) {
      if (mounted) setState(() => _checkingCli = false);
      return;
    }
    final available = await _helper.isGhCliAvailable();
    String? existingToken;
    if (available) {
      existingToken = await _helper.readGhCliToken();
    }
    if (!mounted) return;
    setState(() {
      _checkingCli = false;
      _ghCliAvailable = available;
      _ghCliLoggedIn = existingToken != null && existingToken.isNotEmpty;
    });
  }

  String get _preferredRepoName {
    final v = _repoNameCtrl.text.trim();
    return v.isEmpty ? GitHubSyncConfig.defaultRepoName : v;
  }

  Future<void> _finishWithToken(
    String token, {
    required String authMethod,
    String? oauthClientId,
  }) async {
    if (!mounted || _cancelled) return;
    setState(() {
      _busy = true;
      _errorText = null;
      _statusText = '授权成功，正在读取账号信息并自动检查/创建私有仓库「$_preferredRepoName」...';
    });
    try {
      final summary = await widget.controller.completeGitHubLoginAndSetupRepo(
        token: token,
        authMethod: authMethod,
        oauthClientId: oauthClientId,
        preferredRepoName: _preferredRepoName,
      );
      if (!mounted) return;
      Navigator.of(context).pop(summary);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusText = null;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// 桌面端路径 1：复用本机 GitHub CLI 已登录态，或拉起 `gh auth login --web` 浏览器 OAuth。
  Future<void> _startDesktopGhLogin({required bool forceWebLogin}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
      _userCode = null;
      _verificationUri = null;
      _statusText = forceWebLogin
          ? '正在唤起 GitHub 浏览器 OAuth 登录...'
          : '正在读取本机 GitHub 登录态...';
    });

    if (!forceWebLogin) {
      final token = await _helper.readGhCliToken();
      if (!mounted) return;
      if (token != null && token.isNotEmpty) {
        await _finishWithToken(token, authMethod: 'gh_cli');
        return;
      }
    }

    final session = await _helper.startGhCliWebLogin(
      onCodeReady: (code, uri) {
        if (!mounted || _cancelled) return;
        unawaited(Clipboard.setData(ClipboardData(text: code)));
        setState(() {
          _userCode = code;
          _verificationUri = uri;
          _statusText = '已复制一次性授权码并打开浏览器，请在 GitHub 页面粘贴并点击确认授权...';
        });
      },
    );
    if (!mounted) return;
    if (session == null) {
      setState(() {
        _busy = false;
        _statusText = null;
        _errorText = '未能启动 GitHub 浏览器登录，请改用下方 OAuth Client ID 或 PAT 方式';
      });
      return;
    }
    _cliSession = session;
    final token = await session.tokenFuture;
    if (!mounted || _cancelled) return;
    if (token == null || token.isEmpty) {
      setState(() {
        _busy = false;
        _userCode = null;
        _statusText = null;
        _errorText = '未获取到登录授权（可能已取消或超时），请重试';
      });
      return;
    }
    await _finishWithToken(token, authMethod: 'oauth');
  }

  /// 桌面端路径 2：纯 Dart GitHub OAuth Device Flow（仅需 OAuth App Client ID，无需 Client Secret）。
  Future<void> _startDirectDeviceFlow() async {
    if (_busy) return;
    final clientId = _clientIdCtrl.text.trim();
    if (clientId.isEmpty) {
      setState(() {
        _errorText = '请先填写 GitHub OAuth App 的 Client ID（或点击上方一键浏览器登录）';
      });
      return;
    }

    // 持久化 Client ID，方便下次直接一键弹出浏览器
    widget.controller.updateGitHubSyncConfig(
      widget.controller.githubSyncConfig.copyWith(oauthClientId: clientId),
    );

    setState(() {
      _busy = true;
      _errorText = null;
      _userCode = null;
      _verificationUri = null;
      _statusText = '正在向 GitHub 申请一次性登录授权码...';
    });

    try {
      final device = await widget.controller.requestGitHubDeviceCode(clientId);
      if (!mounted || _cancelled) return;

      await Clipboard.setData(ClipboardData(text: device.userCode));
      final verifyUri = Uri.parse(device.verificationUri);
      await _helper.openUrlInBrowser(verifyUri);

      if (!mounted || _cancelled) return;
      setState(() {
        _userCode = device.userCode;
        _verificationUri = device.verificationUri;
        _statusText = '已自动复制授权码并打开浏览器，完成授权后将自动创建私有仓库...';
      });

      var pollIntervalSec = device.interval.clamp(2, 15);
      final deadline =
          DateTime.now().add(Duration(seconds: device.expiresIn));

      Future<void> scheduleNextPoll() async {
        _pollTimer?.cancel();
        _pollTimer = Timer(Duration(seconds: pollIntervalSec), () async {
          if (!mounted || _cancelled) return;
          if (DateTime.now().isAfter(deadline)) {
            setState(() {
              _busy = false;
              _statusText = null;
              _errorText = '登录授权已超时，请重新点击登录';
            });
            return;
          }
          try {
            final res = await widget.controller.pollGitHubDeviceToken(
              clientId: clientId,
              deviceCode: device.deviceCode,
            );
            if (!mounted || _cancelled) return;
            switch (res.status) {
              case GitHubDevicePollStatus.authorized:
                await _finishWithToken(
                  res.accessToken!,
                  authMethod: 'oauth',
                  oauthClientId: clientId,
                );
              case GitHubDevicePollStatus.pending:
                await scheduleNextPoll();
              case GitHubDevicePollStatus.slowDown:
                pollIntervalSec =
                    (res.interval ?? (pollIntervalSec + 5)).clamp(5, 30);
                await scheduleNextPoll();
              case GitHubDevicePollStatus.expired:
              case GitHubDevicePollStatus.accessDenied:
              case GitHubDevicePollStatus.failed:
                setState(() {
                  _busy = false;
                  _statusText = null;
                  _errorText = res.message ?? 'GitHub OAuth 授权失败';
                });
            }
          } catch (e) {
            if (!mounted || _cancelled) return;
            setState(() {
              _busy = false;
              _statusText = null;
              _errorText = '轮询授权状态失败：$e';
            });
          }
        });
      }

      await scheduleNextPoll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusText = null;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// 路径 3（全端/Web 通用）：输入 Personal Access Token 后自动识别账号并创建私有库。
  Future<void> _submitTokenAutoSetup() async {
    final token = _patCtrl.text.trim();
    if (token.isEmpty) {
      setState(() => _errorText = '请输入 GitHub Personal Access Token');
      return;
    }
    await _finishWithToken(token, authMethod: 'pat');
  }

  void _cancelActiveAuth() {
    _pollTimer?.cancel();
    _cliSession?.cancel();
    _cliSession = null;
    setState(() {
      _busy = false;
      _userCode = null;
      _verificationUri = null;
      _statusText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final hasCustomClientId = _clientIdCtrl.text.trim().isNotEmpty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          '登录后 ExMind 会自动识别你的 GitHub 账号，检查并创建专属私有仓库（不会公开任何导图），并开启自动云端同步。',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: colors.onSurfaceVariant,
          ),
        ),
        AetherTextField(
          key: const ValueKey('gh_auth_repo_name_input'),
          controller: _repoNameCtrl,
          label: '私有同步仓库名（不存在则自动创建）',
          hintText: GitHubSyncConfig.defaultRepoName,
          size: AetherControlSize.small,
          enabled: !_busy,
        ),
        if (_helper.supportsDeviceFlow)
          AetherSegmentedControl<int>(
            size: AetherControlSize.small,
            value: _modeTab,
            onChanged: _busy ? (_) {} : (v) => setState(() => _modeTab = v),
            segments: const [
              AetherSegment<int>(value: 0, label: 'OAuth 浏览器登录'),
              AetherSegment<int>(value: 1, label: 'Token 一键建库'),
            ],
          ),
        if (_userCode != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.28),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  children: [
                    const AetherBusyIndicator(size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '等待浏览器完成 GitHub 授权',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    AetherButton(
                      label: '打开网页',
                      leadingIcon: AetherIcons.openInNew,
                      variant: AetherButtonVariant.text,
                      size: AetherControlSize.small,
                      onPressed: () {
                        final uri = Uri.tryParse(
                          _verificationUri ?? 'https://github.com/login/device',
                        );
                        if (uri != null) {
                          unawaited(_helper.openUrlInBrowser(uri));
                        }
                      },
                    ),
                  ],
                ),
                Center(
                  child: SelectableText(
                    _userCode!,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3.0,
                      fontFamily: 'Cascadia Mono',
                      fontFamilyFallback: const ['Consolas', 'monospace'],
                      color: scheme.primary,
                    ),
                  ),
                ),
                Center(
                  child: Text(
                    '授权码已自动复制，请在浏览器粘贴并确认授权',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (_modeTab == 0 && _helper.supportsDeviceFlow) ...[
          if (_checkingCli)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AetherBusyIndicator(size: 16),
                  SizedBox(width: 8),
                  Text('正在检测本机 GitHub 登录环境...', style: TextStyle(fontSize: 12)),
                ],
              ),
            )
          else ...[
            if (_ghCliAvailable)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text(
                      _ghCliLoggedIn
                          ? '已检测到本机 GitHub 账号登录态，可直接一键自动建库并同步：'
                          : '可直接通过浏览器登录你的 GitHub 账号（免手动建 OAuth App）：',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_ghCliLoggedIn)
                          AetherButton(
                            key: const ValueKey('gh_reuse_cli_btn'),
                            label: '一键授权并自动创建私有库',
                            leadingIcon: AetherIcons.cloudUpload,
                            variant: AetherButtonVariant.filled,
                            size: AetherControlSize.small,
                            onPressed: _busy
                                ? null
                                : () => unawaited(
                                      _startDesktopGhLogin(forceWebLogin: false),
                                    ),
                          ),
                        AetherButton(
                          key: const ValueKey('gh_browser_login_btn'),
                          label: _ghCliLoggedIn
                              ? '切换账号（弹出浏览器登录）'
                              : '弹出浏览器登录 GitHub',
                          leadingIcon: AetherIcons.openInNew,
                          variant: _ghCliLoggedIn
                              ? AetherButtonVariant.outlined
                              : AetherButtonVariant.filled,
                          tone: _ghCliLoggedIn
                              ? AetherTone.neutral
                              : AetherTone.primary,
                          size: AetherControlSize.small,
                          onPressed: _busy
                              ? null
                              : () => unawaited(
                                    _startDesktopGhLogin(forceWebLogin: true),
                                  ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            AetherTextField(
              key: const ValueKey('gh_oauth_client_id_input'),
              controller: _clientIdCtrl,
              label: '或使用自定义 GitHub OAuth App Client ID（Device Flow，无需密钥）',
              hintText: 'Ov23li...（在 GitHub Developer Settings 开启 Device Flow）',
              size: AetherControlSize.small,
              enabled: !_busy,
              onChanged: (_) => setState(() {}),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AetherButton(
                  key: const ValueKey('gh_device_flow_btn'),
                  label: 'OAuth 浏览器登录',
                  leadingIcon: AetherIcons.openInNew,
                  variant: hasCustomClientId
                      ? AetherButtonVariant.filled
                      : AetherButtonVariant.tonal,
                  size: AetherControlSize.small,
                  onPressed: _busy || !hasCustomClientId
                      ? null
                      : () => unawaited(_startDirectDeviceFlow()),
                ),
                AetherButton(
                  label: '去 GitHub 新建 OAuth App',
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () {
                    unawaited(
                      _helper.openUrlInBrowser(
                        Uri.parse(
                          'https://github.com/settings/applications/new?oauth_application[name]=ExMind&oauth_application[url]=https://github.com/Zsdhak1/ExMind&oauth_application[callback_url]=http://127.0.0.1:47832/oauth/callback',
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ],
        ] else ...[
          if (!_helper.supportsDeviceFlow)
            Text(
              '浏览器端受 GitHub OAuth CORS 限制，粘贴一次 GitHub Token（带 repo 权限）即可自动识别账号并创建私有同步库：',
              style: TextStyle(
                fontSize: 12,
                color: colors.onSurfaceVariant,
              ),
            ),
          AetherTextField(
            key: const ValueKey('gh_auth_pat_input'),
            controller: _patCtrl,
            label: 'GitHub Access Token（自动识别账号并建库）',
            hintText: 'ghp_... 或 github_pat_...',
            leadingIcon: AetherIcons.key,
            password: true,
            size: AetherControlSize.small,
            enabled: !_busy,
            onSubmitted: (_) => unawaited(_submitTokenAutoSetup()),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AetherButton(
                key: const ValueKey('gh_auth_pat_submit_btn'),
                label: _busy ? '正在配置私有库...' : '验证账号并自动创建私有库',
                leadingIcon: AetherIcons.cloudUpload,
                variant: AetherButtonVariant.filled,
                size: AetherControlSize.small,
                loading: _busy,
                onPressed: _busy ? null : () => unawaited(_submitTokenAutoSetup()),
              ),
              if (_helper.supportsSystemBrowser)
                AetherButton(
                  label: '快速生成 Token',
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () {
                    unawaited(
                      _helper.openUrlInBrowser(
                        Uri.parse(
                          'https://github.com/settings/tokens/new?description=ExMind+Sync&scopes=repo',
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
        if (_statusText != null && _userCode == null)
          Row(
            children: [
              const AetherBusyIndicator(size: 14),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _statusText!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        if (_errorText != null)
          Text(
            _errorText!,
            style: TextStyle(
              fontSize: 12,
              color: colors.semantic.danger.base,
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            if (_busy && _userCode != null)
              AetherButton(
                label: '取消授权',
                variant: AetherButtonVariant.outlined,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: _cancelActiveAuth,
              ),
            AetherButton(
              label: '关闭',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}
