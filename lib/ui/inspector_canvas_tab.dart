import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'color_picker_popover.dart';
import 'inspector_previews.dart';
import 'inspector_shared.dart';

/// 画布检查器标签页：全局结构、8 套配色方案、背景色、点阵与布局开关。
class InspectorCanvasTab extends StatelessWidget {
  const InspectorCanvasTab({super.key, required this.controller});

  final MindMapController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final project = controller.activeProject;
    if (project == null) return const SizedBox.shrink();

    final cs = project.canvasStyle;
    final activeScheme = NodePalette.schemeById(cs.colorSchemeId);
    final bgPreview = NodePalette.parseHex(cs.backgroundColorHex) ??
        (isDark ? activeScheme.canvasBgDark : activeScheme.canvasBgLight);
    final bgSwatches = buildCanvasColorSwatches(
      cs,
      recentHexes: controller.recentColors,
    );

    void update(CanvasStyle Function(CanvasStyle c) fn) =>
        controller.updateCanvasStyle(fn);

    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final gridGap = isTouch ? 8.0 : 6.0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        const InspectorSectionLabel('导图结构'),
        const SizedBox(height: 8),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: gridGap,
            crossAxisSpacing: gridGap,
            mainAxisExtent: isTouch ? 68 : 60,
          ),
          children: [
            for (final item in const [
              (st: MapStructure.mindMap, label: '思维导图'),
              (st: MapStructure.logicRight, label: '逻辑向右'),
              (st: MapStructure.logicLeft, label: '逻辑向左'),
              (st: MapStructure.brace, label: '括号图'),
              (st: MapStructure.orgChart, label: '组织结构图'),
            ])
              Builder(
                builder: (_) {
                  final selected = cs.structure == item.st;
                  return AetherCard(
                    compact: true,
                    selected: selected,
                    variant: AetherCardVariant.outlined,
                    magneticHover: false,
                    elevateOnHover: false,
                    borderRadius: BorderRadius.circular(8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    onPressed: () =>
                        update((c) => c.copyWith(structure: item.st)),
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          StructureMiniPreview(
                            structure: item.st,
                            accentColor: selected
                                ? scheme.primary
                                : scheme.onSurface.withValues(alpha: 0.72),
                            lineColor: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isTouch ? 12 : 11,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                              color:
                                  selected ? scheme.primary : scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 16),

        const InspectorSectionLabel('配色方案'),
        const SizedBox(height: 8),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: gridGap,
            crossAxisSpacing: gridGap,
            mainAxisExtent: isTouch ? 92 : 78,
          ),
          children: [
            for (final palette in NodePalette.colorSchemes)
              ColorSchemeThumbnailCard(
                palette: palette,
                selected: cs.colorSchemeId == palette.id,
                isDark: isDark,
                onTap: () => controller.applyColorScheme(palette.id),
              ),
          ],
        ),
        const SizedBox(height: 16),

        const InspectorSectionLabel('背景'),
        const SizedBox(height: 8),
        Padding(
          padding: EdgeInsets.symmetric(vertical: isTouch ? 6 : 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  '颜色',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
              if (cs.backgroundColorHex != null) ...[
                AetherButton(
                  label: '恢复默认',
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () =>
                      update((c) => c.copyWith(backgroundColorHex: null)),
                ),
                SizedBox(width: gridGap),
              ],
              InspectorColorTile(
                value: bgPreview,
                swatches: bgSwatches,
                isDefault: cs.backgroundColorHex == null,
                clearLabel: '跟随方案',
                tooltip: '画布背景颜色',
                onChanged: (color) {
                  final hex = colorToHexString(color);
                  recordRecentColor(color);
                  controller.recordRecentColor(hex);
                  update((c) => c.copyWith(backgroundColorHex: hex));
                },
                onClear: () =>
                    update((c) => c.copyWith(backgroundColorHex: null)),
              ),
            ],
          ),
        ),
        InspectorAetherSwitchRow(
          label: '点阵网格',
          value: cs.showGrid,
          onChanged: (v) => update((c) => c.copyWith(showGrid: v)),
        ),
        const SizedBox(height: 9),
        const AetherDivider(),
        const SizedBox(height: 9),

        const InspectorSectionLabel('全局样式'),
        const SizedBox(height: 8),
        InspectorLabeledRow(
          label: '字体',
          child: AetherComboBox<String>(
            size: AetherControlSize.small,
            adaptToMobileSheet: true,
            searchHintText: '筛选...',
            items: const ['default', 'serif', 'mono'],
            value: cs.globalFontFamily,
            labelFor: (v) => switch (v) {
              'serif' => '雅致衬线',
              'mono' => '等宽代码风',
              _ => '默认无衬线',
            },
            onChanged: (v) {
              if (v != null) update((c) => c.copyWith(globalFontFamily: v));
            },
          ),
        ),
        const SizedBox(height: 8),
        InspectorLabeledRow(
          label: '线宽',
          child: AetherComboBox<NodeLineWeight>(
            size: AetherControlSize.small,
            adaptToMobileSheet: true,
            searchHintText: '筛选...',
            items: NodeLineWeight.values,
            value: cs.globalBranchWeight,
            labelFor: (w) => w.label,
            onChanged: (v) {
              if (v != null) update((c) => c.copyWith(globalBranchWeight: v));
            },
          ),
        ),
        InspectorAetherSwitchRow(
          label: '分支线渐细',
          value: cs.globalBranchTapered,
          onChanged: (v) => update((c) => c.copyWith(globalBranchTapered: v)),
        ),
        InspectorAetherSwitchRow(
          label: '彩虹分支',
          value: cs.rainbowBranch,
          onChanged: (v) => update((c) => c.copyWith(rainbowBranch: v)),
        ),
        if (cs.rainbowBranch) ...[
          const SizedBox(height: 4),
          GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: gridGap,
              crossAxisSpacing: gridGap,
              mainAxisExtent: isTouch ? 44 : 36,
            ),
            children: [
              for (final rp in NodePalette.rainbowPalettes)
                Builder(
                  builder: (_) {
                    final selected = cs.rainbowPaletteId == rp.id;
                    return AetherCard(
                      compact: true,
                      selected: selected,
                      variant: AetherCardVariant.outlined,
                      magneticHover: false,
                      elevateOnHover: false,
                      borderRadius: BorderRadius.circular(7),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      onPressed: () =>
                          update((c) => c.copyWith(rainbowPaletteId: rp.id)),
                      child: SizedBox.expand(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (selected) ...[
                              AetherIcon(
                                AetherIcons.check,
                                size: 12,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                rp.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: isTouch ? 12.5 : 11.5,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: selected
                                      ? scheme.primary
                                      : scheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 9),
        const AetherDivider(),
        const SizedBox(height: 9),

        const InspectorSectionLabel('导图显示'),
        InspectorAetherSwitchRow(
          label: '紧凑型布局',
          value: cs.compactLayout,
          onChanged: (v) => update((c) => c.copyWith(compactLayout: v)),
        ),
        InspectorAetherSwitchRow(
          label: '统一同级主题长度',
          value: cs.uniformSiblingWidth,
          onChanged: (v) => update((c) => c.copyWith(uniformSiblingWidth: v)),
        ),
        InspectorAetherSwitchRow(
          label: '显示所有笔记',
          value: cs.showAllNotes,
          onChanged: (v) => update((c) => c.copyWith(showAllNotes: v)),
        ),
        const SizedBox(height: 11),
        const AetherDivider(),
        const SizedBox(height: 11),

        InspectorCustomPropsSection(
          title: '项目级自定义属性',
          props: project.customProps,
          presetKeys: const <String>['周期', '角色', '技术栈', '目标'],
          emptyHint: '补充项目的周期、个人角色与技术栈，跨项目 STAR 总结会自动带入这些背景',
          onUpsert: (k, v, {previousKey}) =>
              controller.setProjectCustomProp(k, v, previousKey: previousKey),
          onRemove: controller.removeProjectCustomProp,
        ),
      ],
    );
  }
}
