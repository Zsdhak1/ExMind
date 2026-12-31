import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../exmind_dialog.dart';

const List<String> settingsMonoFontFallback = <String>[
  'JetBrains Mono',
  'Cascadia Mono',
  'Geist Mono',
  'Consolas',
  'Roboto Mono',
  'monospace',
];

Color settingsMutedPositiveColor(bool isDark) =>
    isDark ? const Color(0xFF34D399) : const Color(0xFF047857);

Color settingsMutedDangerColor(bool isDark) =>
    isDark ? const Color(0xFFF87171) : const Color(0xFFBE123C);

/// 纯中性灰阶：保留原深/浅主题极性，仅靠克制明度差拉开 L0 / L1 / L2 层级。
Color settingsCanvasBg(AetherColorPalette colors, bool isDark) =>
    isDark ? colors.surface : colors.surfaceContainerLow;

Color settingsChromeBg(AetherColorPalette colors, bool isDark) =>
    isDark ? colors.surfaceContainerLow : colors.surface;

Color settingsInsetBg(AetherColorPalette colors, bool isDark) =>
    isDark ? colors.surfaceContainerHigh : colors.surfaceContainerLow;

Color settingsHairlineColor(ColorScheme scheme, bool isDark) =>
    scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.07);

void showSettingsToast(
  BuildContext context,
  String message, {
  AetherFeedbackTone tone = AetherFeedbackTone.info,
}) {
  if (!context.mounted) return;
  try {
    AetherToastManager.of(context).show(message, tone: tone);
  } catch (_) {
    // 允许无 Toast 宿主的单测环境安全忽略提示
  }
}

class SettingsResponsiveItem {
  const SettingsResponsiveItem({
    this.rowKey,
    required this.title,
    this.subtitle,
    this.icon,
    required this.trailing,
    this.mobileControl,
    this.stackOnMobile = true,
  });

  final Key? rowKey;
  final String title;
  final String? subtitle;
  final AetherIconName? icon;
  final Widget trailing;
  final Widget? mobileControl;
  final bool stackOnMobile;
}

/// 统一的 L1 中性卡片容器：基于 AetherCard(outlined) 承载设置区块，统一圆角、描边与光影材质。
Widget buildSettingsSectionCard({
  Key? key,
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.all(16),
}) {
  return AetherCard(
    key: key,
    variant: AetherCardVariant.outlined,
    padding: padding,
    magneticHover: false,
    elevateOnHover: false,
    child: child,
  );
}

/// 响应式设置组：桌面端沿用 `AetherSettingGroup` 单行排布；窄屏（< 430px）自动将宽控件下沉到标题下方全宽展示。
Widget buildSettingsResponsiveGroup({
  required bool stacked,
  required AetherColorPalette colors,
  required List<SettingsResponsiveItem> items,
}) {
  if (!stacked) {
    return AetherSettingGroup(
      children: [
        for (final item in items)
          AetherSettingRow(
            key: item.rowKey,
            title: item.title,
            subtitle: item.subtitle,
            icon: item.icon,
            trailing: item.trailing,
          ),
      ],
    );
  }

  return buildSettingsSectionCard(
    padding: const EdgeInsets.all(4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const AetherDivider(insetStart: 12, insetEnd: 12),
          if (items[i].stackOnMobile)
            Padding(
              key: items[i].rowKey,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (items[i].icon != null) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: AetherIcon(
                            items[i].icon,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AetherText(
                              items[i].title,
                              color: colors.onSurface,
                            ),
                            if (items[i].subtitle != null) ...[
                              const SizedBox(height: 2),
                              AetherText(
                                items[i].subtitle!,
                                role: AetherTypeRole.bodySmall,
                                color: colors.onSurfaceVariant,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  items[i].mobileControl ?? items[i].trailing,
                ],
              ),
            )
          else
            AetherSettingRow(
              key: items[i].rowKey,
              title: items[i].title,
              subtitle: items[i].subtitle,
              icon: items[i].icon,
              trailing: items[i].trailing,
            ),
        ],
      ],
    ),
  );
}

Widget buildSettingsSubSectionLabel(String title, AetherColorPalette colors) {
  return Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: colors.onSurfaceVariant,
      ),
    ),
  );
}

Widget buildSettingsFieldLabel(String text, AetherColorPalette colors) {
  return Text(
    text,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: colors.onSurfaceVariant,
    ),
  );
}

/// 分区级恢复默认卡片：点击后弹出二次确认弹窗，明确列出将被重置的设置项。
class SettingsScopedResetCard extends StatelessWidget {
  const SettingsScopedResetCard({
    super.key,
    required this.buttonKey,
    required this.title,
    required this.description,
    required this.buttonLabel,
    required this.dialogTitle,
    required this.resetFields,
    this.unchangedHint,
    required this.successToast,
    required this.onConfirmReset,
  });

  final Key buttonKey;
  final String title;
  final String description;
  final String buttonLabel;
  final String dialogTitle;
  final List<String> resetFields;
  final String? unchangedHint;
  final String successToast;
  final VoidCallback onConfirmReset;

  Future<void> _handlePressed(BuildContext context) async {
    final colors = AetherTheme.colorsOf(context);
    final confirmed = await showExMindConfirmDialog(
      context: context,
      title: dialogTitle,
      cancelLabel: '取消',
      confirmLabel: '确认恢复',
      destructive: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            '以下设置将恢复为默认值：',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: colors.onSurface,
            ),
          ),
          for (final field in resetFields)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '• ',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: Text(
                    field,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          if (unchangedHint != null)
            Text(
              unchangedHint!,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    if (!confirmed) return;
    onConfirmReset();
    if (context.mounted) {
      showSettingsToast(context, successToast, tone: AetherFeedbackTone.info);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return buildSettingsSectionCard(
      padding: const EdgeInsets.all(14),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            AetherButton(
              key: buttonKey,
              label: buttonLabel,
              leadingIcon: AetherIcons.restartAlt,
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => _handlePressed(context),
            ),
          ],
        ),
      ),
    );
  }
}
