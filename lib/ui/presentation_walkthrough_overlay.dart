import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/widgets.dart';

import '../models/mind_node.dart';
import '../models/presentation_session.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';

/// Compact floating presenter control bar built from AetherUI components.
class PresentationControlBar extends StatelessWidget {
  const PresentationControlBar({
    super.key,
    required this.session,
    required this.activeNode,
    required this.isTouch,
    required this.isCompact,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleSequenceDrawer,
    required this.onToggleSpeakerNotes,
    required this.onToggleLaser,
    required this.onExit,
  });

  final PresentationSessionState session;
  final MindNode? activeNode;
  final bool isTouch;
  final bool isCompact;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToggleSequenceDrawer;
  final VoidCallback onToggleSpeakerNotes;
  final VoidCallback onToggleLaser;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final total = session.totalSteps;
    final current = total == 0 ? 0 : session.currentIndex + 1;
    final hasNote = activeNode?.hasNote ?? false;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: AetherFloatingBar(
        key: const ValueKey('presentation_control_bar'),
        pill: true,
        height: isTouch ? 44 : 38,
        elevation: 1,
        spacing: isCompact ? 3 : 5,
        padding: EdgeInsets.symmetric(horizontal: isCompact ? 8 : 10),
        children: [
          ExMindTooltip(
            message: '上一步 (←)',
            child: AetherIconButton(
              key: const ValueKey('presentation_prev_btn'),
              icon: AetherIcons.chevronLeft,
              semanticLabel: '上一步',
              size: AetherControlSize.small,
              flat: true,
              magneticHover: false,
              onPressed: session.canGoPrevious ? onPrevious : null,
            ),
          ),
          Container(
            key: const ValueKey('presentation_step_counter'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$current / $total',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          ExMindTooltip(
            message: '下一步 (Space / →)',
            child: AetherIconButton(
              key: const ValueKey('presentation_next_btn'),
              icon: AetherIcons.chevronRight,
              semanticLabel: '下一步',
              size: AetherControlSize.small,
              flat: true,
              magneticHover: false,
              onPressed: session.canGoNext ? onNext : null,
            ),
          ),
          Container(
            width: 1,
            height: 18,
            color: colors.outlineVariant.withValues(alpha: 0.55),
          ),
          ExMindTooltip(
            message: session.showSequenceDrawer ? '收起演示顺序' : '演示顺序与跳步',
            child: AetherIconButton(
              key: const ValueKey('presentation_sequence_btn'),
              icon: AetherIcons.viewList,
              semanticLabel: '演示顺序',
              size: AetherControlSize.small,
              flat: true,
              magneticHover: false,
              selected: session.showSequenceDrawer,
              tone: session.showSequenceDrawer
                  ? AetherTone.primary
                  : AetherTone.neutral,
              onPressed: onToggleSequenceDrawer,
            ),
          ),
          ExMindTooltip(
            message: session.showSpeakerNotes ? '隐藏演讲备注 (N)' : '显示演讲备注 (N)',
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                AetherIconButton(
                  key: const ValueKey('presentation_notes_btn'),
                  icon: AetherIcons.stickyNote2,
                  semanticLabel: '演讲备注',
                  size: AetherControlSize.small,
                  flat: true,
                  magneticHover: false,
                  selected: session.showSpeakerNotes,
                  tone: session.showSpeakerNotes
                      ? AetherTone.primary
                      : AetherTone.neutral,
                  onPressed: onToggleSpeakerNotes,
                ),
                if (hasNote && !session.showSpeakerNotes)
                  Positioned(
                    right: 4,
                    top: 4,
                    child: IgnorePointer(
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ExMindTooltip(
            message: session.isLaserActive ? '关闭激光笔 (L)' : '开启激光笔与渐隐标注 (L)',
            child: AetherIconButton(
              key: const ValueKey('presentation_laser_btn'),
              icon: AetherIcons.autoAwesome,
              semanticLabel: '激光笔',
              size: AetherControlSize.small,
              flat: true,
              magneticHover: false,
              selected: session.isLaserActive,
              tone: session.isLaserActive
                  ? AetherTone.danger
                  : AetherTone.neutral,
              onPressed: onToggleLaser,
            ),
          ),
          Container(
            width: 1,
            height: 18,
            color: colors.outlineVariant.withValues(alpha: 0.55),
          ),
          AetherButton(
            key: const ValueKey('presentation_exit_btn'),
            label: isCompact ? '退出' : '退出 (Esc)',
            leadingIcon: AetherIcons.fullscreenExit,
            variant: AetherButtonVariant.text,
            tone: AetherTone.primary,
            size: AetherControlSize.small,
            pill: true,
            onPressed: onExit,
          ),
        ],
      ),
    );
  }
}

/// Collapsible speaker notes drawer rendering [MindNode.note] for the active step.
class PresentationSpeakerNotesDrawer extends StatelessWidget {
  const PresentationSpeakerNotesDrawer({
    super.key,
    required this.session,
    required this.activeNode,
    required this.onClose,
    this.maxHeight,
  });

  final PresentationSessionState session;
  final MindNode? activeNode;
  final VoidCallback onClose;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final nodeTitle =
        (activeNode?.title ?? '').replaceAll('\n', ' ').trim();
    final noteText = activeNode?.note.trim() ?? '';
    final stepNum = session.totalSteps == 0 ? 0 : session.currentIndex + 1;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxHeight ?? 420,
      ),
      child: AetherCard(
        key: const ValueKey('presentation_speaker_notes_drawer'),
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AetherIcon(
                  AetherIcons.stickyNote2,
                  size: 16,
                  color: colors.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '演讲备注 · $stepNum / ${session.totalSteps}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                AetherIconButton(
                  key: const ValueKey('close_speaker_notes_btn'),
                  icon: AetherIcons.close,
                  semanticLabel: '关闭演讲备注',
                  size: AetherControlSize.small,
                  flat: true,
                  magneticHover: false,
                  onPressed: onClose,
                ),
              ],
            ),
            if (nodeTitle.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                nodeTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Container(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: SingleChildScrollView(
                child: noteText.isEmpty
                    ? Text(
                        '当前节点暂无演讲备注。可在编辑模式下的右侧「详情」面板中为节点补充备注要点。',
                        key: const ValueKey('presentation_speaker_notes_empty'),
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.55,
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    : Text(
                        noteText,
                        key: const ValueKey('presentation_speaker_notes_body'),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.6,
                          color: colors.onSurface,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lightweight slide sequence drawer for reordering, jumping, skipping, or resetting steps.
class PresentationSequenceDrawer extends StatelessWidget {
  const PresentationSequenceDrawer({
    super.key,
    required this.controller,
    required this.onJumpToNode,
    required this.onClose,
    this.maxHeight,
  });

  final MindMapController controller;
  final ValueChanged<String> onJumpToNode;
  final VoidCallback onClose;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final project = controller.activeProject;
    final session = controller.presentationSession;
    final hasCustom = controller.activePresentationDeckConfig.hasCustomizations;
    final activeId = session.activeNodeId;
    final allSteps = session.allSteps;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxHeight ?? 440,
      ),
      child: AetherCard(
        key: const ValueKey('presentation_sequence_drawer'),
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AetherIcon(
                  AetherIcons.viewList,
                  size: 16,
                  color: colors.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '演示顺序 (${session.totalSteps}/${allSteps.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (hasCustom)
                  ExMindTooltip(
                    message: '恢复默认深度优先顺序',
                    child: AetherIconButton(
                      key: const ValueKey('presentation_reset_order_btn'),
                      icon: AetherIcons.refresh,
                      semanticLabel: '重置演示顺序',
                      size: AetherControlSize.small,
                      flat: true,
                      magneticHover: false,
                      onPressed: controller.resetPresentationOrder,
                    ),
                  ),
                AetherIconButton(
                  key: const ValueKey('close_sequence_drawer_btn'),
                  icon: AetherIcons.close,
                  semanticLabel: '关闭演示顺序',
                  size: AetherControlSize.small,
                  flat: true,
                  magneticHover: false,
                  onPressed: onClose,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              height: 1,
              color: colors.outlineVariant.withValues(alpha: 0.45),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: allSteps.length,
                itemBuilder: (context, index) {
                  final nodeId = allSteps[index];
                  final node = project?.nodes[nodeId];
                  final title = (node?.title ?? '未命名节点')
                      .replaceAll('\n', ' ')
                      .trim();
                  final isSkipped = session.skippedNodeIds.contains(nodeId);
                  final isCurrent = activeId == nodeId;
                  final visibleIdx = session.visibleSteps.indexOf(nodeId);
                  final canSkip = !isSkipped && session.visibleSteps.length > 1;

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: isSkipped ? null : () => onJumpToNode(nodeId),
                      child: Container(
                        key: ValueKey('presentation_step_row_$nodeId'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? colors.primaryContainer.withValues(alpha: 0.55)
                              : colors.surfaceContainerLow
                                  .withValues(alpha: isSkipped ? 0.25 : 0.55),
                          borderRadius: BorderRadius.circular(8),
                          border: isCurrent
                              ? Border.all(
                                  color: colors.primary.withValues(alpha: 0.6),
                                )
                              : null,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 24,
                              child: Text(
                                isSkipped ? '—' : '${visibleIdx + 1}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: isCurrent
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                title.isEmpty ? '未命名节点' : title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: isCurrent
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isSkipped
                                      ? colors.onSurfaceVariant
                                          .withValues(alpha: 0.55)
                                      : colors.onSurface,
                                  decoration: isSkipped
                                      ? TextDecoration.lineThrough
                                      : TextDecoration.none,
                                ),
                              ),
                            ),
                            AetherIconButton(
                              key: ValueKey('presentation_move_up_$nodeId'),
                              icon: AetherIcons.arrowUpward,
                              semanticLabel: '上移步骤',
                              size: AetherControlSize.small,
                              flat: true,
                              magneticHover: false,
                              onPressed: index > 0
                                  ? () => controller.reorderPresentationStep(
                                        index,
                                        index - 1,
                                      )
                                  : null,
                            ),
                            AetherIconButton(
                              key: ValueKey('presentation_move_down_$nodeId'),
                              icon: AetherIcons.arrowDownward,
                              semanticLabel: '下移步骤',
                              size: AetherControlSize.small,
                              flat: true,
                              magneticHover: false,
                              onPressed: index < allSteps.length - 1
                                  ? () => controller.reorderPresentationStep(
                                        index,
                                        index + 1,
                                      )
                                  : null,
                            ),
                            AetherIconButton(
                              key: ValueKey('presentation_toggle_skip_$nodeId'),
                              icon: isSkipped
                                  ? AetherIcons.visibilityOff
                                  : AetherIcons.visibility,
                              semanticLabel: isSkipped ? '恢复该步骤' : '跳过该步骤',
                              size: AetherControlSize.small,
                              flat: true,
                              magneticHover: false,
                              onPressed: (isSkipped || canSkip)
                                  ? () => controller
                                      .togglePresentationStepSkipped(nodeId)
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Computes the extra viewport padding needed so framed branches stay clear
/// of open speaker notes / sequence drawers during presentation walkthrough.
EdgeInsets computePresentationDrawerPadding({
  required Size viewportSize,
  required PresentationSessionState session,
}) {
  if (!session.isActive) return EdgeInsets.zero;
  final isCompact = viewportSize.width < 680.0;
  if (isCompact) {
    final hasDrawer = session.showSpeakerNotes || session.showSequenceDrawer;
    return EdgeInsets.only(
      bottom: hasDrawer ? math.min(220.0, viewportSize.height * 0.36) : 0.0,
    );
  }
  return EdgeInsets.only(
    left: session.showSequenceDrawer ? 304.0 : 0.0,
    right: session.showSpeakerNotes ? 316.0 : 0.0,
  );
}
