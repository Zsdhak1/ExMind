import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/mind_node.dart';
import '../../services/desktop_tray_service.dart';
import '../../services/harness_bridge_service.dart';
import '../../state/mind_map_controller.dart';
import '../harness_self_setup_card.dart';
import 'settings_shared.dart';

/// 本地 MCP 设置分区：承载本机回环 MCP / Hook 服务配置与接入片段。
class LocalMcpSettingsSection extends StatefulWidget {
  const LocalMcpSettingsSection({
    super.key,
    required this.controller,
    required this.isDark,
    required this.compact,
    required this.isTouch,
  });

  final MindMapController controller;
  final bool isDark;
  final bool compact;
  final bool isTouch;

  @override
  State<LocalMcpSettingsSection> createState() =>
      _LocalMcpSettingsSectionState();
}

class _LocalMcpSettingsSectionState extends State<LocalMcpSettingsSection> {
  int _mcpConfigTab = 0;
  late final TextEditingController _mcpPortField;

  @override
  void initState() {
    super.initState();
    _mcpPortField = TextEditingController(
      text: widget.controller.mcpConfiguredPort.toString(),
    );
    if (DesktopTrayService.instance.isSupported) {
      unawaited(DesktopTrayService.instance.refreshLaunchAtStartup());
      unawaited(DesktopTrayService.instance.refreshMemoryUsage());
    }
  }

  @override
  void dispose() {
    _mcpPortField.dispose();
    super.dispose();
  }

  Future<void> _applyMcpPort(BuildContext toastCtx) async {
    final parsed = int.tryParse(_mcpPortField.text.trim());
    if (parsed == null || parsed < 1024 || parsed > 65535) {
      showSettingsToast(
        toastCtx,
        '端口需在 1024 ~ 65535 之间',
        tone: AetherFeedbackTone.warning,
      );
      return;
    }
    await widget.controller.setMcpPort(parsed);
    if (!toastCtx.mounted) return;
    final err = widget.controller.mcpServerError;
    showSettingsToast(
      toastCtx,
      err ?? '本地 MCP 服务已监听 127.0.0.1:${widget.controller.mcpActivePort}',
      tone: err == null ? AetherFeedbackTone.success : AetherFeedbackTone.danger,
    );
  }

  Future<void> _copyMcpSnippet(BuildContext toastCtx, String snippet) async {
    await Clipboard.setData(ClipboardData(text: snippet));
    if (!toastCtx.mounted) return;
    showSettingsToast(
      toastCtx,
      '已复制接入配置到剪贴板',
      tone: AetherFeedbackTone.success,
    );
  }

  void _simulateHarnessPush(BuildContext toastCtx) {
    final ctrl = widget.controller;
    final targetId = ctrl.selectedNodeId ?? ctrl.activeProject?.rootNodeId;
    if (targetId == null) return;
    ctrl.bindHarnessSession(
      nodeId: targetId,
      harnessName: 'Antigravity',
      sessionId: 'demo-session-01',
      sessionTitle: 'ExMind 阶段二联调对话',
      status: 'running',
      summary: '本地 MCP 联动模拟：正在联调核心模块与单元测试',
      todos: const <HarnessTodoItem>[
        HarnessTodoItem(
          id: 't1',
          title: '读取导图节点上下文与备注',
          isDone: true,
          status: 'done',
        ),
        HarnessTodoItem(
          id: 't2',
          title: '实时推送当前执行 TodoList',
          isDone: false,
          status: 'in_progress',
        ),
        HarnessTodoItem(
          id: 't3',
          title: '完成后回写摘要并勾选节点',
          isDone: false,
          status: 'pending',
        ),
      ],
    );
    showSettingsToast(
      toastCtx,
      '已向当前节点推送模拟进度，关闭设置即可查看卡片状态',
      tone: AetherFeedbackTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final isDark = widget.isDark;
    final compact = widget.compact;
    final isTouch = widget.isTouch;

    return Builder(
      builder: (toastCtx) {
        final snippet = switch (_mcpConfigTab) {
          1 => ExMindMcpProtocol.buildCodexTomlConfig(ctrl.mcpEndpointUrl),
          2 => ExMindMcpProtocol.buildHookCurlSnippet(
              ctrl.hookBaseUrl,
              nodeId: ctrl.selectedNodeId,
            ),
          3 => ExMindMcpProtocol.buildAgentRulesSnippet(ctrl.mcpEndpointUrl),
          _ => ExMindMcpProtocol.buildMcpClientConfigJson(
              ctrl.mcpEndpointUrl,
            ),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ctrl.supportsLocalMcpServer) ...[
              buildSettingsSectionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                '启用本地 MCP / Hook 服务',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                              Text(
                                '仅监听 127.0.0.1 本机地址，供本地工具回传状态与清单',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        AetherSwitch(
                          value: ctrl.mcpServerEnabled,
                          onChanged: (v) =>
                              unawaited(ctrl.setMcpServerEnabled(v)),
                        ),
                      ],
                    ),
                    const AetherDivider(),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 144,
                          child: AetherTextField(
                            controller: _mcpPortField,
                            hintText: '47831',
                            prefix: '端口 ',
                            size: AetherControlSize.small,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.done,
                            scrollPadding: const EdgeInsets.only(bottom: 96),
                            tabularFigures: true,
                            onSubmitted: (_) =>
                                unawaited(_applyMcpPort(toastCtx)),
                          ),
                        ),
                        AetherButton(
                          label: '应用并重启',
                          leadingIcon: AetherIcons.refresh,
                          variant: AetherButtonVariant.outlined,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: () => unawaited(_applyMcpPort(toastCtx)),
                        ),
                        Text(
                          ctrl.mcpEndpointUrl,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamilyFallback: settingsMonoFontFallback,
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    if (ctrl.mcpServerError != null)
                      AetherInlineAlert(
                        tone: AetherFeedbackTone.danger,
                        message: ctrl.mcpServerError!,
                      ),
                  ],
                ),
              ),
              if (DesktopTrayService.instance.isSupported) ...[
                const SizedBox(height: 12),
                ListenableBuilder(
                  listenable: DesktopTrayService.instance,
                  builder: (trayCtx, _) {
                    final tray = DesktopTrayService.instance;
                    final memBytes = tray.lastMemoryUsageBytes;
                    final memLabel = memBytes != null && memBytes > 0
                        ? '当前内存：${(memBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                        : '当前内存：--';
                    return buildSettingsSectionCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(
                                      '关闭窗口时最小化到托盘保活',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      '关闭后卸载画布并释放缓存，本地 MCP 保持运行以便 AI 随时操作',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              AetherSwitch(
                                key: const ValueKey(
                                  'settings_tray_keep_alive_switch',
                                ),
                                value: ctrl.trayKeepAliveEnabled,
                                onChanged: ctrl.setTrayKeepAliveEnabled,
                              ),
                            ],
                          ),
                          const AetherDivider(),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(
                                      '开机静默自启到系统托盘',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      '登录 Windows 后以 --background 静默启动，不弹出主窗口直接保活 MCP',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              AetherSwitch(
                                key: const ValueKey(
                                  'settings_launch_at_startup_switch',
                                ),
                                value: tray.launchAtStartup,
                                onChanged: (enabled) async {
                                  final ok =
                                      await tray.setLaunchAtStartup(enabled);
                                  if (!toastCtx.mounted) return;
                                  if (!ok) {
                                    showSettingsToast(
                                      toastCtx,
                                      '更新开机启动项失败，请检查系统权限',
                                      tone: AetherFeedbackTone.danger,
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                          const AetherDivider(),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              AetherBadge(
                                label: memLabel,
                                tone: AetherTone.neutral,
                              ),
                              AetherButton(
                                key: const ValueKey(
                                  'settings_minimize_to_tray_now_btn',
                                ),
                                label: '立即退入托盘保活',
                                leadingIcon: AetherIcons.minimize,
                                variant: AetherButtonVariant.outlined,
                                tone: AetherTone.neutral,
                                size: AetherControlSize.small,
                                onPressed: () => unawaited(
                                  tray.enterHeadlessTrayMode(
                                    ctrl,
                                    hideNativeWindow: true,
                                  ),
                                ),
                              ),
                              AetherButton(
                                key: const ValueKey('settings_quit_app_btn'),
                                label: '彻底退出应用',
                                variant: AetherButtonVariant.text,
                                tone: AetherTone.danger,
                                size: AetherControlSize.small,
                                onPressed: () =>
                                    unawaited(tray.quitApplication(ctrl)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 12),
            ] else ...[
              const AetherInlineAlert(
                tone: AetherFeedbackTone.info,
                message: '网页端不支持本机监听，仅只读展示桌面端同步的联动快照。',
              ),
              const SizedBox(height: 12),
            ],
            HarnessSelfSetupCard(
              controller: ctrl,
              keyPrefix: 'settings',
              cardKey: const ValueKey('settings_harness_self_setup_card'),
            ),
            const SizedBox(height: 10),
            buildSettingsSubSectionLabel('手动接入配置片段', colors),
            buildSettingsSectionCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: AetherSegmentedControl<int>(
                      size: AetherControlSize.small,
                      value: _mcpConfigTab,
                      onChanged: (v) => setState(() => _mcpConfigTab = v),
                      segments: [
                        const AetherSegment(value: 0, label: 'MCP'),
                        const AetherSegment(value: 1, label: 'Codex'),
                        const AetherSegment(value: 2, label: 'Hook'),
                        AetherSegment(
                          value: 3,
                          label: (compact && isTouch) ? '规则' : 'Agent 规则',
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: settingsInsetBg(colors, isDark),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      snippet,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        fontFamily: settingsMonoFontFallback.first,
                        fontFamilyFallback: settingsMonoFontFallback,
                        color: colors.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      AetherButton(
                        label: '复制接入配置',
                        leadingIcon: AetherIcons.contentCopy,
                        variant: AetherButtonVariant.tonal,
                        size: AetherControlSize.small,
                        onPressed: () =>
                            unawaited(_copyMcpSnippet(toastCtx, snippet)),
                      ),
                      AetherButton(
                        label: '模拟上报到当前节点',
                        leadingIcon: AetherIcons.playArrow,
                        variant: AetherButtonVariant.outlined,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: () => _simulateHarnessPush(toastCtx),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
