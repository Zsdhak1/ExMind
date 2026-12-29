import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/mind_map_controller.dart';
import '../../theme/app_theme.dart';
import '../exmind_tooltip.dart';
import '../surface_tuning_panel.dart';
import 'settings_shared.dart';

/// 外观与光影设置分区：整合主题模式、缩放、密度、强调色与立体光影/手感配置。
class AppearanceSettingsSection extends StatefulWidget {
  const AppearanceSettingsSection({
    super.key,
    required this.controller,
    required this.compact,
    required this.mobileStacked,
  });

  final MindMapController controller;
  final bool compact;
  final bool mobileStacked;

  @override
  State<AppearanceSettingsSection> createState() =>
      _AppearanceSettingsSectionState();
}

class _AppearanceSettingsSectionState extends State<AppearanceSettingsSection> {
  int _previewSegment = 1;
  bool _previewSwitch = true;
  double _previewSlider = 0.4;
  final TextEditingController _previewField = TextEditingController(
    text: 'ExMind 工作台',
  );

  @override
  void dispose() {
    _previewField.dispose();
    super.dispose();
  }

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
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final accent = ctrl.accentSeed.toARGB32();
    final themeSegWidth = widget.compact ? 184.0 : 216.0;
    final scaleWidth = widget.compact ? 200.0 : 240.0;
    final densityWidth = widget.compact ? 176.0 : 204.0;
    final finishWidth = widget.compact ? 204.0 : 256.0;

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
    final densityControl = AetherSegmentedControl<AetherDensity>(
      size: AetherControlSize.small,
      value: ctrl.density,
      onChanged: ctrl.setDensity,
      segments: const [
        AetherSegment(value: AetherDensity.compact, label: '紧凑'),
        AetherSegment(value: AetherDensity.standard, label: '标准'),
        AetherSegment(value: AetherDensity.touch, label: '舒展'),
      ],
    );
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final swatchDim = isTouch ? 32.0 : 24.0;
    final accentSwatches = Wrap(
      spacing: (widget.mobileStacked || isTouch) ? 10 : 8,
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

    final finishControl = AetherSegmentedControl<AetherFinish>(
      size: AetherControlSize.small,
      dynamicLift: true,
      value: ctrl.surfaceFinish,
      onChanged: ctrl.setSurfaceFinish,
      segments: const [
        AetherSegment(value: AetherFinish.dynamic, label: '动感'),
        AetherSegment(value: AetherFinish.relief, label: '浮雕'),
        AetherSegment(value: AetherFinish.shadow, label: '投影'),
        AetherSegment(value: AetherFinish.flat, label: '纯平'),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildSettingsSubSectionLabel('主题与布局', colors),
        buildSettingsResponsiveGroup(
          stacked: widget.mobileStacked,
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
              subtitle: '调节控件高度与留白紧凑度',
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
          stacked: widget.mobileStacked,
          colors: colors,
          items: [
            SettingsResponsiveItem(
              title: '开启立体光影质感',
              subtitle: '启用按钮、滑块与开关的边缘高光与柔和投影',
              icon: AetherIcons.layers,
              stackOnMobile: false,
              trailing: AetherSwitch(
                value: ctrl.surfaceLightingEnabled,
                onChanged: ctrl.setSurfaceLightingEnabled,
              ),
            ),
            if (ctrl.surfaceLightingEnabled)
              SettingsResponsiveItem(
                title: '表面材质模式',
                subtitle: '切换控件光影与层次表现',
                icon: AetherIcons.tune,
                trailing: SizedBox(width: finishWidth, child: finishControl),
                mobileControl: finishControl,
              ),
            if (ctrl.surfaceLightingEnabled &&
                ctrl.surfaceFinish == AetherFinish.dynamic)
              SettingsResponsiveItem(
                title: '阻尼与弹性手感',
                subtitle: '拖动开关和分段滑块时启用档位吸附回弹',
                icon: AetherIcons.touchApp,
                stackOnMobile: false,
                trailing: AetherSwitch(
                  value: ctrl.tactileMotionEnabled,
                  onChanged: ctrl.setTactileMotionEnabled,
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        buildSettingsSubSectionLabel('实时手感试玩区', colors),
        buildSettingsSectionCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Row(
                children: [
                  Expanded(
                    child: AetherSegmentedControl<int>(
                      size: widget.mobileStacked
                          ? AetherControlSize.small
                          : AetherControlSize.standard,
                      dynamicLift: true,
                      value: _previewSegment,
                      onChanged: (v) => setState(() => _previewSegment = v),
                      segments: const [
                        AetherSegment(value: 0, label: '平面'),
                        AetherSegment(value: 1, label: '浮雕'),
                        AetherSegment(value: 2, label: '动感'),
                      ],
                    ),
                  ),
                  SizedBox(width: widget.mobileStacked ? 12 : 16),
                  AetherSwitch(
                    value: _previewSwitch,
                    onChanged: (v) => setState(() => _previewSwitch = v),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AetherButton(
                    label: '主按钮',
                    size: AetherControlSize.small,
                    onPressed: () {},
                  ),
                  AetherButton(
                    label: '次按钮',
                    variant: AetherButtonVariant.tonal,
                    size: AetherControlSize.small,
                    onPressed: () {},
                  ),
                  AetherButton(
                    label: '描边按钮',
                    variant: AetherButtonVariant.outlined,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () {},
                  ),
                ],
              ),
              AetherSlider(
                semanticLabel: '试玩滑块',
                value: _previewSlider,
                onChanged: (value) => setState(() => _previewSlider = value),
              ),
              AetherTextField(
                controller: _previewField,
                leadingIcon: AetherIcons.edit,
                hintText: '输入文本查看聚焦状态',
                textInputAction: TextInputAction.done,
                scrollPadding: const EdgeInsets.only(bottom: 96),
                clearable: true,
              ),
            ],
          ),
        ),
        if (ctrl.surfaceLightingEnabled &&
            ctrl.surfaceFinish != AetherFinish.flat) ...[
          const SizedBox(height: 16),
          SurfaceTuningPanel(controller: ctrl),
        ],
        const SizedBox(height: 16),
        SettingsScopedResetCard(
          buttonKey: const ValueKey('settings_reset_appearance_btn'),
          title: '恢复外观与光影默认',
          description: '重置主题、缩放、密度、强调色与立体光影参数，不影响键盘编辑或 AI 画布动效。',
          buttonLabel: '恢复默认',
          dialogTitle: '恢复外观与光影默认设置？',
          resetFields: const <String>[
            '明暗主题（浅色）、界面整体缩放（100%）、界面密度（标准）、强调色',
            '立体光影质感（开启）、表面材质模式（动感）、阻尼与弹性手感（开启）',
            '高级手感与光影调校参数',
          ],
          unchangedHint: '键盘打字编辑与 AI 画布协作动效等其他分区设置不会被修改。',
          successToast: '已恢复外观与光影默认设置',
          onConfirmReset: ctrl.resetAppearanceAndSurfaceSettings,
        ),
      ],
    );
  }
}
