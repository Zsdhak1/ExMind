import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/mind_map_controller.dart';
import '../../theme/app_theme.dart';
import '../../theme/surface_tuning.dart';
import '../exmind_tooltip.dart';
import 'settings_shared.dart';

/// 外观与光影设置分区：整合主题模式、缩放、密度、强调色与统一光影风格/手感配置。
class AppearanceSettingsSection extends StatelessWidget {
  const AppearanceSettingsSection({
    super.key,
    required this.controller,
    required this.compact,
    required this.mobileStacked,
  });

  final MindMapController controller;
  final bool compact;
  final bool mobileStacked;

  Widget _buildScaleValueChip({
    required double uiScale,
    required VoidCallback onReset,
  }) {
    final percentText = '${(uiScale * 100).round()}%';
    return ExMindTooltip(
      message: '点击恢复 100%',
      child: AetherButton(
        label: percentText,
        variant: AetherButtonVariant.outlined,
        tone: AetherTone.neutral,
        size: AetherControlSize.small,
        pill: false,
        onPressed: onReset,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = controller;
    final colors = AetherTheme.colorsOf(context);
    final accent = ctrl.accentSeed.toARGB32();
    final themeSegWidth = compact ? 184.0 : 216.0;
    final scaleWidth = compact ? 200.0 : 240.0;
    final densityWidth = compact ? 176.0 : 204.0;
    final styleWidth = compact ? 204.0 : 256.0;

    final themeControl = AetherSegmentedControl<ThemeMode>(
      size: AetherControlSize.small,
      value: ctrl.themeMode,
      onChanged: ctrl.setThemeMode,
      segments: const [
        AetherSegment(value: ThemeMode.light, label: '浅色'),
        AetherSegment(value: ThemeMode.dark, label: '深色'),
        AetherSegment(value: ThemeMode.system, label: '跟随系统'),
      ],
    );
    final scaleControl = ValueListenableBuilder<double>(
      valueListenable: ctrl.uiScaleListenable,
      builder: (context, uiScale, _) => Row(
        children: [
          Expanded(
            child: AetherSlider(
              value: uiScale * 100,
              min: 75,
              max: 150,
              divisions: 15,
              defaultValue: 100,
              suffix: '%',
              size: AetherControlSize.small,
              semanticLabel: '界面整体缩放比例',
              onChanged: (v) => ctrl.setUiScale(v / 100.0),
            ),
          ),
          const SizedBox(width: 8),
          _buildScaleValueChip(
            uiScale: uiScale,
            onReset: () => ctrl.setUiScale(1.0),
          ),
        ],
      ),
    );
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final isCompactDensityViewport =
        AppTheme.isCompactDensityViewport(viewportWidth);
    final effectiveDensity = AppTheme.resolveEffectiveDensity(
      ctrl.density,
      viewportWidth: viewportWidth,
    );
    final densityControl = AetherSegmentedControl<AetherDensity>(
      key: const ValueKey('settings_density_segmented_control'),
      size: AetherControlSize.small,
      value: isCompactDensityViewport ? effectiveDensity : ctrl.density,
      onChanged: ctrl.setDensity,
      segments: isCompactDensityViewport
          ? const [
              AetherSegment(value: AetherDensity.compact, label: '紧凑'),
              AetherSegment(value: AetherDensity.touch, label: '舒展'),
            ]
          : const [
              AetherSegment(value: AetherDensity.compact, label: '紧凑'),
              AetherSegment(value: AetherDensity.standard, label: '标准'),
              AetherSegment(value: AetherDensity.touch, label: '舒展'),
            ],
    );
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final swatchDim = isTouch ? 32.0 : 24.0;
    final accentSwatches = Wrap(
      spacing: (mobileStacked || isTouch) ? 10 : 8,
      runSpacing: isTouch ? 10 : 8,
      children: [
        for (final preset in AppTheme.accentPresets)
          ExMindTooltip(
            message: preset.name,
            child: GestureDetector(
              onTap: () => ctrl.setAccentSeed(preset.color),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: swatchDim,
                height: swatchDim,
                padding: EdgeInsets.all(isTouch ? 3 : 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: accent == preset.color.toARGB32()
                        ? preset.color
                        : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: preset.color,
                    shape: BoxShape.circle,
                  ),
                  child: accent == preset.color.toARGB32()
                      ? Center(
                          child: AetherIcon(
                            AetherIcons.check,
                            size: isTouch ? 14 : 11,
                            color: Colors.white,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
      ],
    );

    final styleControl = AetherSegmentedControl<SurfaceStyle>(
      key: const ValueKey('surface_style_selector'),
      size: AetherControlSize.small,
      dynamicLift: true,
      value: ctrl.surfaceStyle,
      onChanged: ctrl.setSurfaceStyle,
      segments: const [
        AetherSegment(value: SurfaceStyle.flat, label: '纯平'),
        AetherSegment(value: SurfaceStyle.subtle, label: '轻柔'),
        AetherSegment(value: SurfaceStyle.standard, label: '标准'),
        AetherSegment(value: SurfaceStyle.expressive, label: '灵动'),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildSettingsSubSectionLabel('主题与布局', colors),
        buildSettingsResponsiveGroup(
          stacked: mobileStacked,
          colors: colors,
          items: [
            SettingsResponsiveItem(
              title: '明暗主题',
              subtitle: '切换浅色、深色或跟随系统外观',
              icon: AetherIcons.contrast,
              trailing: SizedBox(width: themeSegWidth, child: themeControl),
              mobileControl: themeControl,
            ),
            SettingsResponsiveItem(
              title: '界面整体缩放',
              subtitle: '等比调节窗口界面，点击数值恢复 100%',
              icon: AetherIcons.zoomIn,
              trailing: SizedBox(width: scaleWidth, child: scaleControl),
              mobileControl: scaleControl,
            ),
            SettingsResponsiveItem(
              title: '界面密度',
              subtitle: isCompactDensityViewport
                  ? '窄屏默认采用舒展触控密度，可按需切换为紧凑'
                  : '调节控件高度与留白紧凑度',
              icon: AetherIcons.densityMedium,
              trailing: SizedBox(width: densityWidth, child: densityControl),
              mobileControl: densityControl,
            ),
            SettingsResponsiveItem(
              title: '强调色',
              subtitle: '仅用于激活态、主按钮与焦点高亮',
              icon: AetherIcons.palette,
              trailing: accentSwatches,
              mobileControl: accentSwatches,
            ),
          ],
        ),
        const SizedBox(height: 16),
        buildSettingsSubSectionLabel('光影与手感', colors),
        buildSettingsResponsiveGroup(
          stacked: mobileStacked,
          colors: colors,
          items: [
            SettingsResponsiveItem(
              title: '表面光影风格',
              subtitle: '统一控制按钮、滑块与开关的立体光影与层次表现，选择纯平可关闭立体光影',
              icon: AetherIcons.layers,
              trailing: SizedBox(width: styleWidth, child: styleControl),
              mobileControl: styleControl,
            ),
            if (ctrl.surfaceStyle != SurfaceStyle.flat)
              SettingsResponsiveItem(
                title: '阻尼与弹性手感',
                subtitle: '拖动开关和分段滑块时启用档位吸附回弹',
                icon: AetherIcons.touchApp,
                stackOnMobile: false,
                trailing: AetherSwitch(
                  key: const ValueKey('tactile_motion_switch'),
                  value: ctrl.tactileMotionEnabled,
                  onChanged: ctrl.setTactileMotionEnabled,
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SettingsScopedResetCard(
          buttonKey: const ValueKey('settings_reset_appearance_btn'),
          title: '恢复外观与光影默认',
          description: '重置主题、缩放、密度、强调色与表面光影风格，不影响键盘编辑或 AI 画布动效。',
          buttonLabel: '恢复默认',
          dialogTitle: '恢复外观与光影默认设置？',
          resetFields: const <String>[
            '明暗主题（浅色）、界面整体缩放（100%）、界面密度（标准）、强调色',
            '表面光影风格（轻柔）、阻尼与弹性手感（开启）',
          ],
          unchangedHint: '键盘打字编辑与 AI 画布协作动效等其他分区设置不会被修改。',
          successToast: '已恢复外观与光影默认设置',
          onConfirmReset: ctrl.resetAppearanceAndSurfaceSettings,
        ),
      ],
    );
  }
}
