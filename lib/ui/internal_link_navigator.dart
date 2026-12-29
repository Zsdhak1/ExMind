import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/internal_node_link.dart';
import '../services/global_search_service.dart';
import '../state/mind_map_controller.dart';
import 'app_update_dialog.dart';

typedef NavigateToNodeTargetCallback = Future<void> Function(
  ResolvedNodeLinkTarget target,
);

/// 统一处理 Markdown 链接点击：
/// - 内部节点链接（`[[wikilink]]` 与 `exmind://node/...`）绝不交给 `openMarkdownExternalLink`，
///   而是解析跨项目/跨画布目标并跳转；无法解析时给出断链提示。
/// - 外部 URL（`http` / `https` / `mailto`）仍由 `openMarkdownExternalLink` 打开。
Future<bool> handleMarkdownLinkTap(
  BuildContext context, {
  required String url,
  MindMapController? controller,
  NavigateToNodeTargetCallback? onNavigateToNodeTarget,
  Future<void> Function(BuildContext context, String url)? externalLinkOpener,
}) async {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;

  if (isInternalNodeLinkUrl(trimmed)) {
    if (controller == null) {
      _showToastSafe(context, '未找到链接目标节点', AetherFeedbackTone.warning);
      return false;
    }
    final target = await GlobalSearchService.resolveInternalLink(
      controller: controller,
      url: trimmed,
    );
    if (!context.mounted) return false;
    if (target == null) {
      _showToastSafe(context, '未找到链接目标节点（链接可能已失效）', AetherFeedbackTone.warning);
      return false;
    }
    if (onNavigateToNodeTarget != null) {
      await onNavigateToNodeTarget(target);
      return true;
    }
    // 无外层画布回调时回退到控制器级切换
    if (controller.activeProject?.id != target.projectId) {
      await controller.switchProject(target.projectId);
    }
    if (controller.activeProject?.activeSheetId != target.sheetId) {
      controller.switchSheet(target.sheetId);
    }
    if (controller.isDrilledDown) {
      controller.exitDrillDown();
    }
    controller.revealNode(target.nodeId);
    return true;
  }

  final opener = externalLinkOpener ?? openMarkdownExternalLink;
  await opener(context, trimmed);
  return true;
}

void _showToastSafe(
  BuildContext context,
  String message,
  AetherFeedbackTone tone,
) {
  try {
    AetherToastManager.of(context).show(message, tone: tone);
  } catch (_) {
    // 允许无 AetherOverlayHost 的单测环境安全忽略提示
  }
}
