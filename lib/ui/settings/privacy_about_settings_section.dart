import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../../services/app_release_update_service.dart';
import '../../services/telemetry_service.dart';
import '../../services/web_update_service.dart';
import '../../state/mind_map_controller.dart';
import '../app_update_dialog.dart';
import 'settings_shared.dart';

/// 隐私与关于设置分区：承载应用版本、测试版更新通道与凭证存储安全设置。
class PrivacyAboutSettingsSection extends StatefulWidget {
  const PrivacyAboutSettingsSection({
    super.key,
    required this.controller,
    required this.mobileStacked,
    this.appUpdateService,
  });

  final MindMapController controller;
  final bool mobileStacked;
  final AppReleaseUpdateService? appUpdateService;

  @override
  State<PrivacyAboutSettingsSection> createState() =>
      _PrivacyAboutSettingsSectionState();
}

class _PrivacyAboutSettingsSectionState
    extends State<PrivacyAboutSettingsSection> {
  AppReleaseUpdateService get _nativeUpdater =>
      widget.appUpdateService ?? AppReleaseUpdateService.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_nativeUpdater.loadPreferences());
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final nativeUpdater = _nativeUpdater;

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        WebUpdateService.instance,
        nativeUpdater,
      ]),
      builder: (ctx, _) {
        final webUpdater = WebUpdateService.instance;
        final current =
            kIsWeb ? webUpdater.currentVersion : nativeUpdater.currentVersion;
        final webAvailable = webUpdater.availableUpdate;
        final nativeAvailable = nativeUpdater.availableRelease;

        final isNative = !kIsWeb && nativeUpdater.isSupported;
        final pct = (nativeUpdater.downloadProgress * 100).round();
        final channelLabel = nativeUpdater.updateChannel.label;
        final subtitle = webAvailable != null
            ? '发现新版本 ${webAvailable.displayLabel}，点击更新前会自动保存本地更改'
            : (nativeAvailable != null
                ? (nativeUpdater.isDownloading
                    ? '正在下载${nativeAvailable.isPrerelease ? '测试版' : ''} ${nativeAvailable.displayLabel}（$pct%）'
                    : '发现${nativeAvailable.isPrerelease ? '测试版' : '新'}版本 ${nativeAvailable.displayLabel}，支持一键下载并自动更新')
                : (kIsWeb
                    ? '当前 ${current.displayLabel} · 自动检测远端版本并无打扰提示'
                    : (nativeUpdater.statusMessage ??
                        '当前 ${current.displayLabel}（${nativeUpdater.platformLabel} · $channelLabel）')));

        final versionActions = Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (nativeAvailable != null && nativeAvailable.isPrerelease)
              const AetherTag(
                key: ValueKey('settings_beta_available_tag'),
                label: '测试版 Beta',
                tone: AetherTone.warning,
                size: AetherControlSize.small,
              ),
            if (nativeAvailable != null && nativeAvailable.notes.isNotEmpty)
              AetherButton(
                key: const ValueKey('settings_view_release_notes_btn'),
                label: '更新日志',
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: () => unawaited(
                  showAppReleaseUpdateDialog(
                    ctx,
                    updater: nativeUpdater,
                    beforeInstall: ctrl.flushSave,
                  ),
                ),
              ),
            if (webAvailable != null)
              AetherButton(
                key: const ValueKey('settings_apply_update_btn'),
                label: webUpdater.isApplying ? '更新中...' : '立即更新',
                leadingIcon: AetherIcons.refresh,
                variant: AetherButtonVariant.filled,
                size: AetherControlSize.small,
                onPressed: webUpdater.isApplying
                    ? null
                    : () => unawaited(
                          webUpdater.applyUpdate(
                            beforeReload: ctrl.flushSave,
                          ),
                        ),
              )
            else if (nativeAvailable != null)
              Builder(
                builder: (toastCtx) => AetherButton(
                  key: const ValueKey('settings_apply_update_btn'),
                  label: nativeUpdater.isDownloading
                      ? '下载 $pct%'
                      : (nativeUpdater.isInstalling
                          ? '安装中...'
                          : (nativeUpdater.isReadyToInstall
                              ? (nativeUpdater.isWindows
                                  ? '重启安装'
                                  : '安装 APK')
                              : (nativeAvailable.isPrerelease
                                  ? '下载测试版'
                                  : '下载更新'))),
                  leadingIcon: AetherIcons.download,
                  variant: AetherButtonVariant.filled,
                  size: AetherControlSize.small,
                  onPressed: (nativeUpdater.isDownloading ||
                          nativeUpdater.isInstalling)
                      ? null
                      : () async {
                          final res = await nativeUpdater.downloadAndInstall(
                            beforeInstall: ctrl.flushSave,
                          );
                          if (!toastCtx.mounted) return;
                          if (!res.started) {
                            showSettingsToast(
                              toastCtx,
                              res.message,
                              tone: AetherFeedbackTone.warning,
                            );
                          }
                        },
                ),
              ),
            if (webUpdater.isSupported || isNative)
              Builder(
                builder: (toastCtx) => AetherButton(
                  key: const ValueKey('settings_check_update_btn'),
                  label: (webUpdater.isChecking || nativeUpdater.isChecking)
                      ? '检查中...'
                      : '检查更新',
                  variant: AetherButtonVariant.outlined,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: (webUpdater.isChecking ||
                          nativeUpdater.isChecking ||
                          nativeUpdater.isDownloading)
                      ? null
                      : () async {
                          if (webUpdater.isSupported) {
                            final found = await webUpdater.checkForUpdate(
                              forceCheckDev: true,
                            );
                            if (!toastCtx.mounted) return;
                            if (found && webUpdater.availableUpdate != null) {
                              showSettingsToast(
                                toastCtx,
                                '发现新版本 ${webUpdater.availableUpdate!.displayLabel}',
                                tone: AetherFeedbackTone.info,
                              );
                            } else if (webUpdater.lastError != null) {
                              showSettingsToast(
                                toastCtx,
                                webUpdater.lastError!,
                                tone: AetherFeedbackTone.warning,
                              );
                            } else {
                              showSettingsToast(
                                toastCtx,
                                '已是最新版本（${current.displayLabel}）',
                                tone: AetherFeedbackTone.success,
                              );
                            }
                          } else {
                            final found = await nativeUpdater.checkForUpdate(
                              silent: false,
                            );
                            if (!toastCtx.mounted) return;
                            if (found &&
                                nativeUpdater.availableRelease != null) {
                              final rel = nativeUpdater.availableRelease!;
                              showSettingsToast(
                                toastCtx,
                                rel.isPrerelease
                                    ? '发现测试版更新 ${rel.displayLabel}'
                                    : '发现正式版更新 ${rel.displayLabel}',
                                tone: AetherFeedbackTone.info,
                              );
                            } else if (nativeUpdater.lastError != null) {
                              showSettingsToast(
                                toastCtx,
                                nativeUpdater.lastError!,
                                tone: AetherFeedbackTone.warning,
                              );
                            } else {
                              showSettingsToast(
                                toastCtx,
                                nativeUpdater.statusMessage ??
                                    '已是最新版本（${current.displayLabel}）',
                                tone: AetherFeedbackTone.success,
                              );
                            }
                          }
                        },
                ),
              )
            else
              Text(
                current.displayLabel,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
          ],
        );

        final showWebEphemeral = kIsWeb || ctrl.usesEphemeralCredentialStore;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            buildSettingsSubSectionLabel('凭证与隐私安全', colors),
            buildSettingsResponsiveGroup(
              stacked: widget.mobileStacked,
              colors: colors,
              items: [
                SettingsResponsiveItem(
                  rowKey: const ValueKey('settings_telemetry_row'),
                  title: '匿名版本统计与崩溃日志',
                  subtitle:
                      '仅上报版本号、系统平台与脱敏报错堆栈，不含任何导图内容与个人账号信息，可随时关闭',
                  icon: AetherIcons.shield,
                  stackOnMobile: false,
                  trailing: ListenableBuilder(
                    listenable: TelemetryService.instance,
                    builder: (context, _) => AetherSwitch(
                      key: const ValueKey('settings_telemetry_switch'),
                      value: TelemetryService.instance.enabled,
                      onChanged: (v) =>
                          unawaited(TelemetryService.instance.setEnabled(v)),
                    ),
                  ),
                ),
                if (showWebEphemeral)
                  SettingsResponsiveItem(
                    rowKey: const ValueKey(
                      'settings_web_ephemeral_credentials_row',
                    ),
                    title: '仅在当前标签页保留敏感凭证（安全模式）',
                    subtitle: ctrl.webEphemeralCredentials
                        ? '已开启：AI Key、GitHub Token 与分享撤销令牌仅存于 sessionStorage，关闭标签页后自动清除'
                        : '默认关闭：凭证保留在浏览器本地存储，关闭标签页后仍维持登录态与 72 小时分享管理权限；公共设备建议开启',
                    icon: AetherIcons.lock,
                    stackOnMobile: false,
                    trailing: Builder(
                      builder: (toastCtx) => AetherSwitch(
                        key: const ValueKey(
                          'settings_web_ephemeral_credentials_switch',
                        ),
                        value: ctrl.webEphemeralCredentials,
                        onChanged: (enabled) {
                          ctrl.setWebEphemeralCredentials(enabled);
                          showSettingsToast(
                            toastCtx,
                            enabled
                                ? '已开启仅当前标签页保留凭证：关闭标签页后将自动登出并清除本地密钥'
                                : '已切回跨标签页保留凭证：重新打开标签页将保持登录态',
                            tone: AetherFeedbackTone.info,
                          );
                        },
                      ),
                    ),
                  )
                else
                  SettingsResponsiveItem(
                    rowKey: const ValueKey('settings_local_credentials_info_row'),
                    title: '敏感凭证仅存本机安全存储',
                    subtitle: 'AI API Key 与 GitHub 访问令牌仅保存于当前设备，不会写入导图文件',
                    icon: AetherIcons.lock,
                    stackOnMobile: false,
                    trailing: Text(
                      '本机隔离',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            if (showWebEphemeral && ctrl.webEphemeralCredentials)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: AetherInlineAlert(
                  key: ValueKey('settings_web_ephemeral_notice'),
                  tone: AetherFeedbackTone.info,
                  title: '当前标签页会话存储模式已开启',
                  message:
                      '关闭此浏览器标签页后，AI API Key、GitHub 登录凭证以及已创建分享链接的撤销令牌将被浏览器自动清除，下次访问需重新登录或填写。',
                ),
              ),
            if (ctrl.credentialStorageWarning != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: AetherInlineAlert(
                  key: const ValueKey('settings_credential_warning_alert'),
                  tone: AetherFeedbackTone.warning,
                  title: '安全存储写入受限',
                  message: ctrl.credentialStorageWarning!,
                ),
              ),
            const SizedBox(height: 16),
            buildSettingsSubSectionLabel('应用版本与更新', colors),
            buildSettingsResponsiveGroup(
              stacked: widget.mobileStacked,
              colors: colors,
              items: [
                SettingsResponsiveItem(
                  rowKey: const ValueKey('settings_version_update_row'),
                  title: '应用版本与更新',
                  subtitle: subtitle,
                  icon: AetherIcons.info,
                  trailing: versionActions,
                  mobileControl: versionActions,
                ),
                if (!kIsWeb)
                  SettingsResponsiveItem(
                    rowKey: const ValueKey('settings_beta_channel_row'),
                    title: '接收测试版（Beta）更新',
                    subtitle: nativeUpdater.includeBetaUpdates
                        ? '已开启：检查并接收测试版（Beta）及更高正式版更新，随时可切回正式版'
                        : '默认关闭，仅接收正式版（Stable）更新；开启后可提前体验包含不稳定改动的测试版',
                    icon: AetherIcons.autoAwesome,
                    stackOnMobile: false,
                    trailing: Builder(
                      builder: (toastCtx) => AetherSwitch(
                        key: const ValueKey('settings_beta_channel_switch'),
                        value: nativeUpdater.includeBetaUpdates,
                        onChanged: nativeUpdater.isInstalling
                            ? null
                            : (enabled) async {
                                await nativeUpdater.setIncludeBetaUpdates(
                                  enabled,
                                  recheck: isNative,
                                );
                                if (!toastCtx.mounted) return;
                                showSettingsToast(
                                  toastCtx,
                                  enabled
                                      ? '已切换至测试版（Beta）更新通道'
                                      : (nativeUpdater
                                              .isCurrentVersionPrerelease
                                          ? '已切回正式版通道；不支持自动降级，将等待不低于当前版本的正式版发布'
                                          : '已切回正式版（Stable）更新通道'),
                                  tone: AetherFeedbackTone.info,
                                );
                              },
                      ),
                    ),
                  ),
              ],
            ),
            if (!kIsWeb && nativeUpdater.includeBetaUpdates)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: AetherInlineAlert(
                  key: ValueKey('settings_beta_warning_alert'),
                  tone: AetherFeedbackTone.warning,
                  title: '测试版通道风险与切换说明',
                  message:
                      '测试版（Beta）包含尚在验证中的新特性与调整，可能存在不稳定或交互变更。随时可关闭上方开关切回正式版通道；程序不支持从测试版自动降级到旧正式版，切回后将在发布版本号不低于当前测试版的正式版时自动过渡。',
                ),
              )
            else if (!kIsWeb &&
                !nativeUpdater.includeBetaUpdates &&
                nativeUpdater.isCurrentVersionPrerelease)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: AetherInlineAlert(
                  key: const ValueKey('settings_beta_downgrade_notice'),
                  tone: AetherFeedbackTone.info,
                  title: '当前安装版本为测试版（v${nativeUpdater.currentVersion.version}）',
                  message:
                      '已切回正式版（Stable）更新通道。当前更新机制不支持从测试版自动回退到旧版本正式版，将在后续发布版本号不低于当前测试版的正式版后自动推送升级。',
                ),
              ),
            if (nativeUpdater.lastError != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: AetherInlineAlert(
                  tone: AetherFeedbackTone.danger,
                  message: nativeUpdater.lastError!,
                ),
              ),
            if (nativeUpdater.isDownloading)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: AetherProgressBar(
                  value: nativeUpdater.totalBytes > 0
                      ? nativeUpdater.downloadProgress
                      : null,
                ),
              ),
          ],
        );
      },
    );
  }
}
