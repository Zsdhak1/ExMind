import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:material_ui/material_ui.dart';

import '../state/mind_map_controller.dart';
import '../theme/surface_tuning.dart';

class SurfaceTuningPanel extends StatelessWidget {
  const SurfaceTuningPanel({super.key, required this.controller});
  final MindMapController controller;

  @override
  Widget build(BuildContext context) {
    return AetherExpander(
      title: '高级手感与光影',
      icon: AetherIcons.tune,
      child: ValueListenableBuilder<SurfaceTuning>(
        valueListenable: controller.surfaceTuning,
        builder: (context, tuning, _) => _controls(context, tuning),
      ),
    );
  }

  Widget _controls(BuildContext context, SurfaceTuning tuning) {
    final finish = controller.surfaceFinish;
    final dynamicMode = finish == AetherFinish.dynamic;
    final tactile = controller.tactileMotionEnabled;
    final depth = dynamicMode && tuning.usesDepth(tactile);
    final apply = controller.setSurfaceTuning;
    final colors = AetherTheme.colorsOf(context);
    Widget heading(String label) => Text(
      label,
      style: TextStyle(
        color: colors.onSurface,
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
    );
    Widget hint(String label) => Text(
      label,
      style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
    );
    Widget slider(SurfaceSetting setting) {
      final scale = setting.percent ? 100.0 : 1.0;
      final control = AetherSlider(
        key: ValueKey(setting),
        semanticLabel: setting.label,
        size: AetherControlSize.small,
        value: tuning[setting] * scale,
        min: setting.min * scale,
        max: setting.max * scale,
        divisions: setting.divisions,
        defaultValue: SurfaceTuning.defaults[setting] * scale,
        bipolar: setting.min < 0,
        showValueLabel: true,
        valueLabelWidth: 72,
        suffix: setting.percent
            ? '%'
            : setting == SurfaceSetting.lift
            ? ''
            : ' px',
        decimals: setting.percent
            ? 0
            : setting.step == .5
            ? 1
            : 2,
        onChanged: (v) => apply(tuning.change(setting, v / scale)),
      );
      final label = Text(setting.label, style: const TextStyle(fontSize: 13));
      return LayoutBuilder(
        builder: (_, bounds) => bounds.maxWidth < 360
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [label, control],
              )
            : Row(
                children: [
                  SizedBox(width: 116, child: label),
                  Expanded(child: control),
                ],
              ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        heading('手感与光影预设'),
        AetherSegmentedControl<AetherSurfacePreset?>(
          size: AetherControlSize.small,
          value: tuning.preset,
          onChanged: (value) => apply(tuning.select(value)),
          segments: const [
            AetherSegment(value: AetherSurfacePreset.subtle, label: '轻柔'),
            AetherSegment(value: AetherSurfacePreset.standard, label: '标准'),
            AetherSegment(value: AetherSurfacePreset.expressive, label: '灵动'),
            AetherSegment(value: null, label: '自定义'),
          ],
        ),
        hint('调整后立即生效。点击滑块右侧的数值可恢复该项默认值。'),
        if (dynamicMode && tactile) ...[
          const AetherDivider(),
          heading('交互手感'),
          slider(SurfaceSetting.pull),
          slider(SurfaceSetting.detent),
          slider(SurfaceSetting.rebound),
        ] else if (!dynamicMode)
          hint('切换到动感材质可调节交互手感和立体质感。')
        else ...[
          hint('开启阻尼与弹性手感可调节随动、吸附和回弹，并恢复实体效果。'),
          Row(
            children: [
              Expanded(child: heading('仅使用动态投影')),
              AetherSwitch(
                value: tuning.shadowOnly,
                onChanged: (v) => apply(tuning.withShadowOnly(v)),
              ),
            ],
          ),
        ],
        if (depth) ...[
          const AetherDivider(),
          heading('立体质感'),
          slider(SurfaceSetting.rise),
          slider(SurfaceSetting.thickness),
          slider(SurfaceSetting.gap),
        ],
        const AetherDivider(),
        heading('光照与投影'),
        if (dynamicMode) slider(SurfaceSetting.parallax),
        slider(SurfaceSetting.direction),
        slider(SurfaceSetting.intensity),
        if (finish != AetherFinish.shadow) ...[
          slider(SurfaceSetting.edge),
          slider(SurfaceSetting.recess),
        ],
        slider(SurfaceSetting.opacity),
        slider(SurfaceSetting.distance),
        slider(SurfaceSetting.blur),
        if (dynamicMode && !depth) slider(SurfaceSetting.lift),
        Align(
          alignment: Alignment.centerRight,
          child: AetherButton(
            label: '恢复高级设置默认值',
            size: AetherControlSize.small,
            variant: AetherButtonVariant.text,
            onPressed: () => apply(SurfaceTuning.defaults),
          ),
        ),
      ],
    );
  }
}
