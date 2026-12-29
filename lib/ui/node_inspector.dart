import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../state/mind_map_controller.dart';
import 'ai_assistant_widgets.dart';
import 'exmind_tooltip.dart';
import 'inspector_canvas_tab.dart';
import 'inspector_details_tab.dart';
import 'inspector_style_tab.dart';
import 'internal_link_navigator.dart';

/// 右侧可收起检查器面板：
/// - `样式`：次级预设、可折叠形状/填充/边框/固定宽、文本（含 B/I/S/U 与 Markdown 双向联动）、结构、分支终点与粗细、自动编号、Emoji、同步子分支与重设；
/// - `画布`：结构预览选择、8 套整图配色方案、背景色、点阵网格、全局字体/线宽/彩虹分支、紧凑布局、统一同级宽度、显示所有笔记；
/// - `详情`：任务开关、截止日期、Markdown 正文与备注编辑/预览。
class NodeInspector extends StatelessWidget {
  const NodeInspector({
    super.key,
    required this.controller,
    required this.tabIndex,
    required this.onTabChanged,
    required this.onClose,
    required this.onOpenAiSettings,
    required this.onOpenMcpSettings,
    this.focusNoteRequestToken = 0,
    this.onFocusNode,
    this.onNavigateToNodeTarget,
    this.isMobileSheet = false,
    this.isSheetFull = false,
    this.onToggleSheetDetent,
  });

  final MindMapController controller;
  final int tabIndex;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onClose;
  final VoidCallback onOpenAiSettings;
  final VoidCallback onOpenMcpSettings;
  final int focusNoteRequestToken;
  final ValueChanged<String>? onFocusNode;
  final NavigateToNodeTargetCallback? onNavigateToNodeTarget;
  final bool isMobileSheet;
  final bool isSheetFull;
  final VoidCallback? onToggleSheetDetent;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final node = controller.selectedNode;

    return Material(
      type: isMobileSheet ? MaterialType.transparency : MaterialType.canvas,
      color: isMobileSheet ? null : colors.surfaceContainerLow,
      child: Column(
        children: [
          // 顶部标签栏 + 可选全屏/半屏切换 + 收起按钮
          Padding(
            padding: isMobileSheet
                ? const EdgeInsets.fromLTRB(12, 2, 8, 8)
                : const EdgeInsets.fromLTRB(10, 8, 6, 8),
            child: Row(
              children: [
                Expanded(
                  child: AetherSegmentedControl<int>(
                    size: AetherControlSize.small,
                    dynamicLift: true,
                    value: tabIndex,
                    onChanged: onTabChanged,
                    segments: const [
                      AetherSegment<int>(value: 0, label: '样式'),
                      AetherSegment<int>(value: 1, label: '画布'),
                      AetherSegment<int>(value: 2, label: '详情'),
                      AetherSegment<int>(value: 3, label: 'AI'),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                if (isMobileSheet && onToggleSheetDetent != null) ...[
                  ExMindTooltip(
                    message: isSheetFull ? '半屏预览' : '展开全屏',
                    child: AetherIconButton(
                      key: const ValueKey('inspector_toggle_sheet_detent_btn'),
                      icon: isSheetFull
                          ? AetherIcons.fullscreenExit
                          : AetherIcons.fullscreen,
                      semanticLabel: isSheetFull ? '半屏预览' : '展开全屏',
                      size: AetherControlSize.small,
                      onPressed: onToggleSheetDetent,
                    ),
                  ),
                  const SizedBox(width: 2),
                ],
                ExMindTooltip(
                  message: '收起右侧面板',
                  child: AetherIconButton(
                    icon: AetherIcons.close,
                    semanticLabel: '收起右侧面板',
                    size: AetherControlSize.small,
                    onPressed: onClose,
                  ),
                ),
              ],
            ),
          ),
          const AetherDivider(),
          Expanded(
            child: switch (tabIndex) {
              1 => InspectorCanvasTab(controller: controller),
              2 => node == null
                  ? _emptySelection(colors)
                  : InspectorDetailsTab(
                      controller: controller,
                      node: node,
                      onOpenMcpSettings: onOpenMcpSettings,
                      focusNoteRequestToken: focusNoteRequestToken,
                      onNavigateToNodeTarget: onNavigateToNodeTarget,
                    ),
              3 => node == null
                  ? _emptySelection(colors)
                  : NodeAiChatTab(
                      controller: controller,
                      node: node,
                      onOpenAiSettings: onOpenAiSettings,
                      onFocusNode: onFocusNode,
                    ),
              _ => node == null
                  ? _emptySelection(colors)
                  : InspectorStyleTab(controller: controller, node: node),
            },
          ),
        ],
      ),
    );
  }

  Widget _emptySelection(AetherColorPalette colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: AetherEmptyState(
          illustration: AetherIcon(
            AetherIcons.touchApp,
            size: 36,
            color: colors.onSurfaceVariant.withValues(alpha: 0.7),
          ),
          title: '未选中节点',
          description: '先选中一个节点再调整样式或详情',
        ),
      ),
    );
  }
}
