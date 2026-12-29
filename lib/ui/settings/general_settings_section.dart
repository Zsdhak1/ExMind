import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/mind_map_controller.dart';
import 'settings_shared.dart';

/// 通用与编辑设置分区：承载键盘编辑行为与分区级恢复默认。
class GeneralSettingsSection extends StatelessWidget {
  const GeneralSettingsSection({
    super.key,
    required this.controller,
    required this.mobileStacked,
  });

  final MindMapController controller;
  final bool mobileStacked;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildSettingsSubSectionLabel('键盘与编辑行为', colors),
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
          ],
        ),
        const SizedBox(height: 16),
        SettingsScopedResetCard(
          buttonKey: const ValueKey('settings_reset_general_btn'),
          title: '恢复通用与编辑默认',
          description: '仅恢复本分区的键盘交互偏好，不影响外观主题、光影材质或 AI 设置。',
          buttonLabel: '恢复默认',
          dialogTitle: '恢复通用与编辑默认设置？',
          resetFields: const <String>[
            '选中节点直接打字编辑（恢复为开启）',
          ],
          unchangedHint: '其他分区（外观与光影、AI 助手、同步与备份等）设置将保持不变。',
          successToast: '已恢复通用与编辑默认设置',
          onConfirmReset: controller.resetEditingSettings,
        ),
      ],
    );
  }
}
