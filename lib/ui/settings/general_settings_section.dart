import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/mind_map_controller.dart';
import 'settings_shared.dart';

/// 通用与编辑设置分区：承载启动视图、键盘与画布交互偏好及分区级恢复默认。
class GeneralSettingsSection extends StatelessWidget {
  const GeneralSettingsSection({
    super.key,
    required this.controller,
    required this.compact,
    required this.mobileStacked,
  });

  final MindMapController controller;
  final bool compact;
  final bool mobileStacked;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final startupViewWidth = compact ? 172.0 : 196.0;
    final wheelModeSegWidth = compact ? 164.0 : 188.0;
    final blankDoubleClickSegWidth = compact ? 228.0 : 264.0;

    final startupViewControl = AetherSegmentedControl<StartupViewMode>(
      key: const ValueKey('settings_startup_view_segmented'),
      size: AetherControlSize.small,
      value: controller.startupView,
      onChanged: controller.setStartupView,
      segments: const [
        AetherSegment(value: StartupViewMode.lastProject, label: '上次项目'),
        AetherSegment(value: StartupViewMode.projectHome, label: '项目主页'),
      ],
    );
    final wheelModeControl = AetherSegmentedControl<CanvasWheelMode>(
      key: const ValueKey('canvas_wheel_mode_segmented'),
      size: AetherControlSize.small,
      value: controller.canvasWheelMode,
      onChanged: controller.setCanvasWheelMode,
      segments: const [
        AetherSegment(value: CanvasWheelMode.zoom, label: '缩放画布'),
        AetherSegment(value: CanvasWheelMode.pan, label: '平移画布'),
      ],
    );
    final blankDoubleClickControl =
        AetherSegmentedControl<CanvasBlankDoubleClickAction>(
      key: const ValueKey('canvas_blank_double_click_segmented'),
      size: AetherControlSize.small,
      value: controller.canvasBlankDoubleClickAction,
      onChanged: controller.setCanvasBlankDoubleClickAction,
      segments: const [
        AetherSegment(
          value: CanvasBlankDoubleClickAction.createFloatingNode,
          label: '自由主题',
        ),
        AetherSegment(
          value: CanvasBlankDoubleClickAction.fitToScreen,
          label: '适应屏幕',
        ),
        AetherSegment(
          value: CanvasBlankDoubleClickAction.none,
          label: '无动作',
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildSettingsSubSectionLabel('常规', colors),
        buildSettingsResponsiveGroup(
          stacked: mobileStacked,
          colors: colors,
          items: [
            SettingsResponsiveItem(
              rowKey: const ValueKey('settings_startup_view_row'),
              title: '启动视图',
              subtitle: '选择启动应用时默认进入上次项目或项目主页',
              icon: AetherIcons.home,
              trailing: SizedBox(
                width: startupViewWidth,
                child: startupViewControl,
              ),
              mobileControl: startupViewControl,
            ),
          ],
        ),
        const SizedBox(height: 16),
        buildSettingsSubSectionLabel('键盘与交互', colors),
        buildSettingsResponsiveGroup(
          stacked: mobileStacked,
          colors: colors,
          items: [
            SettingsResponsiveItem(
              rowKey: const ValueKey('settings_single_char_type_to_edit_row'),
              title: '选中节点直接打字编辑',
              subtitle: '关闭后，在画布按单字符键不会直接覆盖节点标题（仍可按 F2 或双击进入编辑）',
              icon: AetherIcons.keyboard,
              stackOnMobile: false,
              trailing: AetherSwitch(
                key: const ValueKey('single_char_type_to_edit_switch'),
                value: controller.singleCharTypeToEditEnabled,
                onChanged: controller.setSingleCharTypeToEditEnabled,
              ),
            ),
            SettingsResponsiveItem(
              rowKey: const ValueKey('settings_canvas_wheel_mode_row'),
              title: '滚轮默认行为',
              subtitle: '平移模式下按住 Ctrl / Command + 滚轮缩放，Shift + 滚轮横向平移',
              icon: AetherIcons.mouse,
              trailing: SizedBox(
                width: wheelModeSegWidth,
                child: wheelModeControl,
              ),
              mobileControl: wheelModeControl,
            ),
            SettingsResponsiveItem(
              rowKey: const ValueKey('settings_canvas_blank_double_click_row'),
              title: '双击空白画布',
              subtitle: '自定义双击空白画布时的默认动作',
              icon: AetherIcons.touchApp,
              trailing: SizedBox(
                width: blankDoubleClickSegWidth,
                child: blankDoubleClickControl,
              ),
              mobileControl: blankDoubleClickControl,
            ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsScopedResetCard(
          buttonKey: const ValueKey('settings_reset_general_btn'),
          title: '恢复通用与编辑默认',
          description: '仅恢复本分区的启动与画布交互偏好，不影响外观主题、光影材质或 AI 设置。',
          buttonLabel: '恢复默认',
          dialogTitle: '恢复通用与编辑默认设置？',
          resetFields: const <String>[
            '启动视图（恢复为上次项目）',
            '选中节点直接打字编辑（恢复为开启）',
            '滚轮默认行为（恢复为缩放画布）、双击空白画布（恢复为自由主题）',
          ],
          unchangedHint: '其他分区（外观与光影、AI 助手、同步与备份等）设置将保持不变。',
          successToast: '已恢复通用与编辑默认设置',
          onConfirmReset: controller.resetEditingSettings,
        ),
      ],
    );
  }
}
