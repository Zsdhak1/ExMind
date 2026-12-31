import 'dart:async';
import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../models/github_sync_config.dart';
import '../services/github_oauth_helper.dart';
import '../services/github_sync_service.dart';
import '../state/mind_map_controller.dart';

/// 弹出 GitHub OAuth 账号登录与自动创建私有同步仓库向导弹窗。
Future<GitHubSetupSummary?> showGitHubAuthDialog(
  BuildContext context, {
  required MindMapController controller,
  GitHubOAuthHelper? oauthHelper,
  http.Client? httpClient,
}) {
  return showAetherDialog<GitHubSetupSummary>(
    context: context,
    width: 470,
    adaptToBottomSheet: true,
    header: const Row(
      children: [
        AetherIcon(AetherIcons.cloudUpload, size: 18),
        SizedBox(width: 8),
        Expanded(child: Text('登录 GitHub 并自动配置私有库')),
      ],
    ),
    builder: (_) => _GitHubAuthDialogBody(
      controller: controller,
      oauthHelper: oauthHelper,
      httpClient: httpClient,
    ),
  );
}

class _GitHubAuthDialogBody extends StatefulWidget {
  const _GitHubAuthDialogBody({
    required this.controller,
    this.oauthHelper,
    this.httpClient,
  });

  final MindMapController controller;
  final GitHubOAuthHelper? oauthHelper;
  final http.Client? httpClient;

  @override
  State<_GitHubAuthDialogBody> createState() => _GitHubAuthDialogBodyState();
}

class _GitHubAuthDialogBodyState extends State<_GitHubAuthDialogBody>
    with WidgetsBindingObserver {
  late final GitHubOAuthHelper _helper;
  late final TextEditingController _repoNameCtrl;
  late final TextEditingController _clientIdCtrl;
  late final TextEditingController _patCtrl;

  bool _checkingEnv = true;
  bool _ghCliAvailable = false;
  bool _ghCliLoggedIn = false;
  WebOAuthServerStatus? _webOAuthStatus;
  WebOAuthServerStatus? _nativeOAuthStatus;

  bool _busy = false;
  bool _waitingWebPopup = false;
  bool _waitingNativeOAuth = false;
  bool _nativeCodeCopied = false;
  Timer? _copyFeedbackTimer;
  String? _statusText;
  String? _errorText;

  // Device Flow / CLI Web Login / 原生一键浏览器登录运行态
  String? _userCode;
  String? _verificationUri;
  Timer? _pollTimer;
  bool _cancelled = false;
  int _authAttemptId = 0;
  GhCliWebLoginSession? _cliSession;
  NativeBrowserOAuthSession? _nativeSession;

  int _modeTab = 0; // 0: OAuth 浏览器登录, 1: Token 一键建库

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _helper = widget.oauthHelper ?? GitHubOAuthHelper.instance;
    final cfg = widget.controller.githubSyncConfig;
    _repoNameCtrl = TextEditingController(
      text: cfg.repo.trim().isNotEmpty
          ? cfg.repo.trim()
          : GitHubSyncConfig.defaultRepoName,
    );
    _clientIdCtrl = TextEditingController(text: cfg.effectiveOAuthClientId);
    _patCtrl = TextEditingController(text: cfg.token);
    unawaited(_probeAuthEnvironment());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingNativeOAuth) {
      _nativeSession?.triggerImmediatePoll();
    }
  }

  bool _isAttemptStale(int attemptId) =>
      !mounted || _cancelled || attemptId != _authAttemptId;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelled = true;
    _authAttemptId++;
    _pollTimer?.cancel();
    _pollTimer = null;
    _copyFeedbackTimer?.cancel();
    _copyFeedbackTimer = null;
    _cliSession?.cancel();
    _nativeSession?.cancel();
    if (_waitingWebPopup) {
      _helper.cancelWebOAuthPopup();
    }
    _repoNameCtrl.dispose();
    _clientIdCtrl.dispose();
    _patCtrl.dispose();
    super.dispose();
  }

  Future<void> _probeAuthEnvironment() async {
    if (mounted) {
      setState(() {
        _checkingEnv = true;
      });
    }
    if (_helper.supportsWebOAuthPopup) {
      final baseUri = GitHubOAuthHelper.resolveWebOAuthBaseUri(
        currentOrigin: _helper.webOrigin,
      );
      final status = baseUri == null
          ? WebOAuthServerStatus.unreachable
          : await _helper.checkWebOAuthServer(
              baseUri,
              client: widget.httpClient,
            );
      if (!mounted) return;
      setState(() {
        _checkingEnv = false;
        _webOAuthStatus = status;
        // 服务端在线且尚未配置凭据时仍留在 OAuth 页给出清晰指引；完全无服务端则默认切到 Token 页
        if (!status.reachable) {
          _modeTab = 1;
        }
      });
      return;
    }

    if (!_helper.supportsDeviceFlow && !_helper.supportsNativeBrowserOAuth) {
      if (mounted) {
        setState(() {
          _checkingEnv = false;
          _modeTab = 1;
        });
      }
      return;
    }

    final nativeBaseUri = _helper.supportsNativeBrowserOAuth
        ? _helper.defaultNativeOAuthBaseUri
        : null;
    final nativeProbeFuture = nativeBaseUri == null
        ? Future<WebOAuthServerStatus>.value(WebOAuthServerStatus.unreachable)
        : _helper.checkWebOAuthServer(
            nativeBaseUri,
            client: widget.httpClient,
          );
    final ghAvailableFuture = _helper.isGhCliAvailable();

    final nativeStatus = await nativeProbeFuture;
    final available = await ghAvailableFuture;
    String? existingToken;
    if (available) {
      existingToken = await _helper.readGhCliToken();
    }
    if (!mounted) return;
    setState(() {
      _checkingEnv = false;
      _nativeOAuthStatus = nativeStatus;
      _ghCliAvailable = available;
      _ghCliLoggedIn = existingToken != null && existingToken.isNotEmpty;
    });
  }

  String get _preferredRepoName {
    final v = _repoNameCtrl.text.trim();
    return v.isEmpty ? GitHubSyncConfig.defaultRepoName : v;
  }

  static String _generateNonce() {
    final rng = math.Random.secure();
    const alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-';
    return List<String>.generate(
      24,
      (_) => alphabet[rng.nextInt(alphabet.length)],
    ).join();
  }

  Future<void> _finishWithToken(
    String token, {
    required String authMethod,
    required int attemptId,
    String? oauthClientId,
  }) async {
    if (_isAttemptStale(attemptId)) return;
    setState(() {
      _busy = true;
      _waitingWebPopup = false;
      _waitingNativeOAuth = false;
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
      if (!mounted || _isAttemptStale(attemptId)) return;
      Navigator.of(context).pop(summary);
    } catch (e) {
      if (_isAttemptStale(attemptId)) return;
      setState(() {
        _busy = false;
        _statusText = null;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// 网页端标准 OAuth 2.0 授权码弹窗登录（同源服务端完成令牌交换）。
  Future<void> _startWebOAuthLogin() async {
    if (_busy) return;
    final attemptId = ++_authAttemptId;
    final baseUri = GitHubOAuthHelper.resolveWebOAuthBaseUri(
      currentOrigin: _helper.webOrigin,
    );
    if (baseUri == null) {
      setState(() {
        _errorText = '无法解析当前网页来源地址，请改用 Token 一键建库';
      });
      return;
    }

    final nonce = _generateNonce();
    final loginUri = baseUri.replace(
      path: '/auth/github/login',
      queryParameters: <String, String>{
        'origin': _helper.webOrigin,
        'nonce': nonce,
      },
    );
    final portSuffix = baseUri.hasPort ? ':${baseUri.port}' : '';
    final expectedOrigin = '${baseUri.scheme}://${baseUri.host}$portSuffix';

    setState(() {
      _busy = true;
      _waitingWebPopup = true;
      _errorText = null;
      _statusText = '已打开 GitHub 授权小窗，请在弹窗内完成登录与授权...';
    });

    try {
      final token = await _helper.startWebOAuthPopup(
        loginUri: loginUri,
        expectedOrigin: expectedOrigin,
        nonce: nonce,
      );
      if (_isAttemptStale(attemptId)) return;
      if (token == null || token.isEmpty) {
        setState(() {
          _busy = false;
          _waitingWebPopup = false;
          _statusText = null;
        });
        return;
      }
      await _finishWithToken(
        token,
        authMethod: 'oauth',
        attemptId: attemptId,
      );
    } catch (e) {
      if (_isAttemptStale(attemptId)) return;
      setState(() {
        _busy = false;
        _waitingWebPopup = false;
        _statusText = null;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// 原生端（Android / Desktop）一键浏览器 OAuth 2.0 登录（复用线上 OAuth 服务端 + Deep Link/轮询双通道）。
  Future<void> _startNativeBrowserOAuth() async {
    if (_busy) return;
    final attemptId = ++_authAttemptId;
    final baseUri = _helper.defaultNativeOAuthBaseUri;
    if (baseUri == null) {
      setState(() {
        _errorText = '未配置有效的 OAuth 服务端地址，请改用 Token 一键建库';
      });
      return;
    }

    _copyFeedbackTimer?.cancel();
    _copyFeedbackTimer = null;
    setState(() {
      _busy = true;
      _waitingNativeOAuth = true;
      _nativeCodeCopied = false;
      _errorText = null;
      _userCode = null;
      _verificationUri = null;
      _statusText = '正在向 OAuth 服务端申请一次性授权码...';
    });

    try {
      final session = await _helper.startNativeBrowserOAuth(
        baseUri: baseUri,
        client: widget.httpClient,
      );
      if (_isAttemptStale(attemptId)) {
        session.cancel();
        return;
      }
      _nativeSession = session;
      unawaited(Clipboard.setData(ClipboardData(text: session.userCode)));
      setState(() {
        _statusText = _helper.isMobilePlatform
            ? '授权码已复制，请打开浏览器粘贴授权码并完成 GitHub 授权'
            : '授权码已复制，请点击打开浏览器输入授权码并完成 GitHub 授权...';
      });

      final token = await session.tokenFuture;
      if (_isAttemptStale(attemptId)) return;
      _nativeSession = null;
      if (token == null || token.isEmpty) {
        setState(() {
          _busy = false;
          _waitingNativeOAuth = false;
          _statusText = null;
        });
        return;
      }
      await _finishWithToken(
        token,
        authMethod: 'oauth',
        attemptId: attemptId,
      );
    } catch (e) {
      if (_isAttemptStale(attemptId)) return;
      _nativeSession = null;
      setState(() {
        _busy = false;
        _waitingNativeOAuth = false;
        _statusText = null;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// 桌面端路径 1：复用本机 GitHub CLI 已登录态，或拉起 `gh auth login --web` 浏览器 OAuth。
  Future<void> _startDesktopGhLogin({required bool forceWebLogin}) async {
    if (_busy) return;
    final attemptId = ++_authAttemptId;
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
      if (_isAttemptStale(attemptId)) return;
      if (token != null && token.isNotEmpty) {
        await _finishWithToken(
          token,
          authMethod: 'gh_cli',
          attemptId: attemptId,
        );
        return;
      }
    }

    final session = await _helper.startGhCliWebLogin(
      onCodeReady: (code, uri) {
        if (_isAttemptStale(attemptId)) return;
        unawaited(Clipboard.setData(ClipboardData(text: code)));
        setState(() {
          _userCode = code;
          _verificationUri = uri;
          _statusText = '已复制一次性授权码并打开浏览器，请在 GitHub 页面粘贴并点击确认授权...';
        });
      },
    );
    if (_isAttemptStale(attemptId)) {
      session?.cancel();
      return;
    }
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
    if (_isAttemptStale(attemptId)) return;
    _cliSession = null;
    if (token == null || token.isEmpty) {
      setState(() {
        _busy = false;
        _userCode = null;
        _statusText = null;
        _errorText = '未获取到登录授权（可能已取消或超时），请重试';
      });
      return;
    }
    await _finishWithToken(
      token,
      authMethod: 'oauth',
      attemptId: attemptId,
    );
  }

  /// 桌面端路径 2：纯 Dart GitHub OAuth Device Flow（仅需 OAuth App Client ID，无需 Client Secret）。
  Future<void> _startDirectDeviceFlow() async {
    if (_busy) return;
    final attemptId = ++_authAttemptId;
    final clientId = _clientIdCtrl.text.trim();
    if (clientId.isEmpty) {
      setState(() {
        _errorText = '请先填写 GitHub OAuth App 的 Client ID（或点击上方一键浏览器登录）';
      });
      return;
    }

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
      if (_isAttemptStale(attemptId)) return;

      await Clipboard.setData(ClipboardData(text: device.userCode));
      if (_isAttemptStale(attemptId)) return;
      final verifyUri = Uri.parse(device.verificationUri);
      await _helper.openUrlInBrowser(verifyUri);

      if (_isAttemptStale(attemptId)) return;
      setState(() {
        _userCode = device.userCode;
        _verificationUri = device.verificationUri;
        _statusText = '已自动复制授权码并打开浏览器，完成授权后将自动创建私有仓库...';
      });

      var pollIntervalSec = device.interval.clamp(2, 15);
      final deadline =
          DateTime.now().add(Duration(seconds: device.expiresIn));

      Future<void> scheduleNextPoll() async {
        if (_isAttemptStale(attemptId)) return;
        _pollTimer?.cancel();
        _pollTimer = Timer(Duration(seconds: pollIntervalSec), () async {
          if (_isAttemptStale(attemptId)) return;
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
            if (_isAttemptStale(attemptId)) return;
            switch (res.status) {
              case GitHubDevicePollStatus.authorized:
                await _finishWithToken(
                  res.accessToken!,
                  authMethod: 'oauth',
                  attemptId: attemptId,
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
            if (_isAttemptStale(attemptId)) return;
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
      if (_isAttemptStale(attemptId)) return;
      setState(() {
        _busy = false;
        _statusText = null;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// 全端通用：输入 Personal Access Token 后自动识别账号并创建私有库。
  Future<void> _submitTokenAutoSetup() async {
    if (_busy) return;
    final token = _patCtrl.text.trim();
    if (token.isEmpty) {
      setState(() => _errorText = '请输入 GitHub Personal Access Token');
      return;
    }
    final attemptId = ++_authAttemptId;
    await _finishWithToken(
      token,
      authMethod: 'pat',
      attemptId: attemptId,
    );
  }

  void _cancelActiveAuth() {
    _authAttemptId++;
    _pollTimer?.cancel();
    _pollTimer = null;
    _copyFeedbackTimer?.cancel();
    _copyFeedbackTimer = null;
    _cliSession?.cancel();
    _cliSession = null;
    _nativeSession?.cancel();
    _nativeSession = null;
    if (_waitingWebPopup) {
      _helper.cancelWebOAuthPopup();
    }
    setState(() {
      _busy = false;
      _waitingWebPopup = false;
      _waitingNativeOAuth = false;
      _nativeCodeCopied = false;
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
    final showOAuthTab = _helper.supportsDeviceFlow ||
        _helper.supportsWebOAuthPopup ||
        _helper.supportsNativeBrowserOAuth;
    final nativeOAuthReady = _nativeOAuthStatus?.reachable == true &&
        _nativeOAuthStatus?.configured == true &&
        _nativeOAuthStatus?.nativeSupported == true;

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
          textInputAction: TextInputAction.next,
          enabled: !_busy,
        ),
        if (showOAuthTab)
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
          AetherCard(
            variant: AetherCardVariant.outlined,
            magneticHover: false,
            elevateOnHover: false,
            padding: const EdgeInsets.all(14),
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
        else if (_modeTab == 0 && _helper.supportsWebOAuthPopup) ...[
          if (_checkingEnv)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AetherBusyIndicator(size: 16),
                  SizedBox(width: 8),
                  Text('正在连接 OAuth 授权服务...', style: TextStyle(fontSize: 12)),
                ],
              ),
            )
          else if (_webOAuthStatus?.reachable == true &&
              _webOAuthStatus?.configured == true)
            AetherCard(
              variant: AetherCardVariant.filled,
              compact: true,
              magneticHover: false,
              elevateOnHover: false,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Text(
                    '点击下方按钮弹出 GitHub 官方授权窗口，确认后自动识别账号并配置私有同步库（密钥仅保存在服务端）。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      AetherButton(
                        key: const ValueKey('gh_web_oauth_login_btn'),
                        label: _waitingWebPopup ? '等待弹窗授权...' : '用 GitHub 账号登录',
                        leadingIcon: AetherIcons.login,
                        variant: AetherButtonVariant.filled,
                        size: AetherControlSize.small,
                        loading: _waitingWebPopup,
                        onPressed: _busy
                            ? null
                            : () => unawaited(_startWebOAuthLogin()),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else if (_webOAuthStatus?.reachable == true)
            AetherInlineAlert(
              tone: AetherFeedbackTone.warning,
              title: 'OAuth 服务已在线，等待填入凭据',
              message:
                  '请先在 GitHub 创建 OAuth App（回调地址填 ${_webOAuthStatus?.callbackUrl ?? '${_helper.webOrigin}/auth/github/callback'}），并将 Client ID / Secret 写入服务器 /etc/exmind-oauth.env 后重启服务。',
              action: AetherButton(
                label: '改用 Token 登录',
                variant: AetherButtonVariant.tonal,
                size: AetherControlSize.small,
                onPressed: () => setState(() => _modeTab = 1),
              ),
            )
          else
            AetherInlineAlert(
              tone: AetherFeedbackTone.info,
              title: '当前站点未挂载 OAuth 后端',
              message: '本地纯静态预览模式请切换到「Token 一键建库」，或部署到已挂载 /auth/github/* 的正式域名使用。',
              action: AetherButton(
                label: '切换到 Token',
                variant: AetherButtonVariant.tonal,
                size: AetherControlSize.small,
                onPressed: () => setState(() => _modeTab = 1),
              ),
            ),
        ] else if (_modeTab == 0 &&
            (_helper.supportsNativeBrowserOAuth || _helper.supportsDeviceFlow)) ...[
          if (_waitingNativeOAuth)
            AetherCard(
              key: const ValueKey('gh_native_oauth_waiting_card'),
              variant: AetherCardVariant.outlined,
              magneticHover: false,
              elevateOnHover: false,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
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
                    ],
                  ),
                  if (_nativeSession != null) ...[
                    Center(
                      child: SelectableText(
                        _nativeSession!.userCode,
                        key: const ValueKey('gh_native_oauth_user_code'),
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
                    Text(
                      _helper.isMobilePlatform
                          ? '一次性授权码已自动复制。请点击下方「打开浏览器验证」，粘贴授权码并完成 GitHub 授权，完成后会自动跳回 ExMind。'
                          : '一次性授权码已自动复制。请点击下方「打开浏览器验证」，输入授权码并完成 GitHub 授权。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    SelectableText(
                      _nativeSession!.verificationUri.toString(),
                      key: const ValueKey('gh_native_oauth_verification_url'),
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'Cascadia Mono',
                        fontFamilyFallback: const ['Consolas', 'monospace'],
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ] else
                    Text(
                      _statusText ?? '正在准备授权会话...',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_nativeSession != null)
                        AetherButton(
                          key: const ValueKey('gh_native_oauth_open_browser_btn'),
                          label: '打开浏览器验证',
                          leadingIcon: AetherIcons.openInNew,
                          variant: AetherButtonVariant.filled,
                          size: AetherControlSize.small,
                          onPressed: () async {
                            final uri = _nativeSession!.verificationUri;
                            final opened = await _helper.openUrlInBrowser(uri);
                            if (!opened && mounted) {
                              setState(() {
                                _errorText =
                                    '无法打开系统浏览器，请手动访问 ${uri.toString()} 或改用 Token 登录';
                              });
                            }
                          },
                        ),
                      if (_nativeSession != null)
                        AetherButton(
                          key: const ValueKey('gh_native_oauth_copy_code_btn'),
                          label: _nativeCodeCopied ? '已复制' : '复制授权码',
                          leadingIcon: _nativeCodeCopied
                              ? AetherIcons.check
                              : AetherIcons.contentCopy,
                          variant: AetherButtonVariant.outlined,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: () {
                            unawaited(
                              Clipboard.setData(
                                ClipboardData(text: _nativeSession!.userCode),
                              ),
                            );
                            _copyFeedbackTimer?.cancel();
                            setState(() => _nativeCodeCopied = true);
                            _copyFeedbackTimer = Timer(
                              const Duration(seconds: 2),
                              () {
                                if (!mounted) return;
                                setState(() => _nativeCodeCopied = false);
                              },
                            );
                          },
                        ),
                      if (_nativeSession != null)
                        AetherButton(
                          label: '已授权，立即检查',
                          leadingIcon: AetherIcons.refresh,
                          variant: AetherButtonVariant.tonal,
                          size: AetherControlSize.small,
                          onPressed: () =>
                              _nativeSession?.triggerImmediatePoll(),
                        ),
                    ],
                  ),
                ],
              ),
            )
          else if (_checkingEnv)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AetherBusyIndicator(size: 16),
                  SizedBox(width: 8),
                  Text('正在连接 GitHub OAuth 登录环境...', style: TextStyle(fontSize: 12)),
                ],
              ),
            )
          else ...[
            if (nativeOAuthReady)
              AetherCard(
                key: const ValueKey('gh_native_oauth_card'),
                variant: AetherCardVariant.filled,
                compact: true,
                magneticHover: false,
                elevateOnHover: false,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    Text(
                      _helper.isMobilePlatform
                          ? '点击下方按钮直接打开系统浏览器完成 GitHub 官方授权，授权后自动返回 ExMind 并创建私有同步库（无需填写 Client ID 或手动生成 Token）。'
                          : '点击下方按钮直接通过浏览器完成 GitHub 官方授权并自动创建私有同步库（无需本机安装 GitHub CLI 或自建 OAuth App）。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AetherButton(
                          key: const ValueKey('gh_native_oauth_login_btn'),
                          label: '用 GitHub 账号一键登录',
                          leadingIcon: AetherIcons.login,
                          variant: AetherButtonVariant.filled,
                          size: AetherControlSize.small,
                          onPressed: _busy
                              ? null
                              : () => unawaited(_startNativeBrowserOAuth()),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else if (_helper.supportsNativeBrowserOAuth &&
                _helper.isMobilePlatform)
              AetherInlineAlert(
                key: const ValueKey('gh_native_oauth_unavailable_alert'),
                tone: AetherFeedbackTone.warning,
                title: _nativeOAuthStatus?.reachable == true
                    ? '线上 OAuth 服务暂未就绪'
                    : '暂时无法连接 OAuth 授权服务',
                message: _nativeOAuthStatus?.reachable == true
                    ? '当前服务端尚未开启移动端一键授权或未填写凭据，你可以稍后重试，或直接改用 Token 一键建库。'
                    : '请检查网络连接后重试，或切换为「Token 一键建库」直接完成配置。',
                action: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AetherButton(
                      label: '重试连接',
                      variant: AetherButtonVariant.outlined,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: () => unawaited(_probeAuthEnvironment()),
                    ),
                    AetherButton(
                      label: '改用 Token',
                      variant: AetherButtonVariant.tonal,
                      size: AetherControlSize.small,
                      onPressed: () => setState(() => _modeTab = 1),
                    ),
                  ],
                ),
              ),
            if (_ghCliAvailable)
              AetherCard(
                variant: AetherCardVariant.filled,
                compact: true,
                magneticHover: false,
                elevateOnHover: false,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Text(
                      _ghCliLoggedIn
                          ? '已检测到本机 GitHub CLI 登录态，也可直接一键复用：'
                          : '也可使用本机 GitHub CLI 进行浏览器登录：',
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
                            label: '一键复用本机 GitHub 登录态',
                            leadingIcon: AetherIcons.cloudUpload,
                            variant: nativeOAuthReady
                                ? AetherButtonVariant.tonal
                                : AetherButtonVariant.filled,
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
                              ? '切换账号（GitHub CLI）'
                              : '通过 GitHub CLI 登录',
                          leadingIcon: AetherIcons.login,
                          variant: AetherButtonVariant.outlined,
                          tone: AetherTone.neutral,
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
            if (_helper.supportsDeviceFlow) ...[
              AetherTextField(
                key: const ValueKey('gh_oauth_client_id_input'),
                controller: _clientIdCtrl,
                label: '高级：使用自定义 GitHub OAuth App Client ID（Device Flow）',
                hintText: 'Ov23li...（留空即可，仅自建 OAuth App 时填写）',
                size: AetherControlSize.small,
                textInputAction: TextInputAction.done,
                enabled: !_busy,
                onChanged: (_) => setState(() {}),
                onSubmitted: _busy || !hasCustomClientId
                    ? null
                    : (_) => unawaited(_startDirectDeviceFlow()),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AetherButton(
                    key: const ValueKey('gh_device_flow_btn'),
                    label: 'Device Flow 登录',
                    leadingIcon: AetherIcons.login,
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
          ],
        ] else ...[
          AetherTextField(
            key: const ValueKey('gh_auth_pat_input'),
            controller: _patCtrl,
            label: 'GitHub Access Token（自动识别账号并建库）',
            hintText: 'ghp_... 或 github_pat_...',
            leadingIcon: AetherIcons.key,
            password: true,
            size: AetherControlSize.small,
            textInputAction: TextInputAction.done,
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
        if (_statusText != null && _userCode == null && !_waitingNativeOAuth)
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
          AetherInlineAlert(
            tone: AetherFeedbackTone.danger,
            message: _errorText!,
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            if (_busy &&
                (_userCode != null || _waitingWebPopup || _waitingNativeOAuth))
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
