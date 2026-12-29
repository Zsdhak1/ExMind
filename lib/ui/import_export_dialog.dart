import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

enum ImportExportAction {
  exportPng,
  copyPng,
  exportSvg,
  exportPdf,
  exportMarkdown,
  exportXmind,
  exportJson,
  importFile,
  exportWorkspaceBackup,
  restoreWorkspaceBackup,
  openProjectHistory,
}

/// 居中轻量「导入 / 导出中心」弹窗：一键导出高清图片、复制图片、Markdown、JSON 及导入 .xmind / .md / .json。
Future<ImportExportAction?> showImportExportDialog(
  BuildContext context, {
  required String projectName,
}) {
  return showAetherDialog<ImportExportAction>(
    context: context,
    width: 460,
    adaptToBottomSheet: true,
    header: Builder(
      builder: (dialogCtx) {
        final colors = AetherTheme.colorsOf(dialogCtx);
        final scheme = colors.scheme;
        return Row(
          children: [
            Expanded(
              child: Text(
                '导入与导出',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                projectName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        );
      },
    ),
    builder: (dialogCtx) {
      final scheme = AetherTheme.colorsOf(dialogCtx).scheme;
      final isDark = scheme.brightness == Brightness.dark;

      Widget actionItem({
        required Key key,
        required AetherIconName icon,
        required String title,
        required String subtitle,
        required ImportExportAction action,
      }) {
        return AetherListItem(
          key: key,
          title: title,
          subtitle: subtitle,
          leading: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.05),
              borderRadius: BorderRadius.circular(8),
            ),
            child: AetherIcon(icon, size: 16, color: scheme.onSurface),
          ),
          trailing: AetherIcon(
            AetherIcons.chevronRight,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          onPressed: () => Navigator.of(dialogCtx).pop(action),
        );
      }

      final maxBodyHeight =
          math.max(260.0, math.min(520.0, MediaQuery.sizeOf(dialogCtx).height * 0.62));
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxBodyHeight),
        child: SingleChildScrollView(
          child: Column(
          key: const ValueKey('import_export_dialog'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '导出当前导图',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            AetherCard(
              variant: AetherCardVariant.outlined,
              padding: const EdgeInsets.all(4),
              magneticHover: false,
              elevateOnHover: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  actionItem(
                    key: const ValueKey('action_export_png'),
                    icon: AetherIcons.image,
                    title: '导出高清 PNG 图片',
                    subtitle: '2x 清晰度完整渲染全图（含外框、概要与联系线）',
                    action: ImportExportAction.exportPng,
                  ),
                  const AetherDivider(insetStart: 12, insetEnd: 12),
                  actionItem(
                    key: const ValueKey('action_copy_png'),
                    icon: AetherIcons.contentCopy,
                    title: '复制高清图片到剪贴板',
                    subtitle: '生成高清导图并直接粘贴至微信、飞书或文档',
                    action: ImportExportAction.copyPng,
                  ),
                  const AetherDivider(insetStart: 12, insetEnd: 12),
                  actionItem(
                    key: const ValueKey('action_export_svg'),
                    icon: AetherIcons.description,
                    title: '导出矢量 SVG 图片 (.svg)',
                    subtitle: '无限缩放不失真，保留连线、外框、概要与手绘标注',
                    action: ImportExportAction.exportSvg,
                  ),
                  const AetherDivider(insetStart: 12, insetEnd: 12),
                  actionItem(
                    key: const ValueKey('action_export_pdf'),
                    icon: AetherIcons.article,
                    title: '导出矢量 PDF 文档 (.pdf)',
                    subtitle: '支持单页自适应与多页平铺打印，内嵌高清中文字体',
                    action: ImportExportAction.exportPdf,
                  ),
                  const AetherDivider(insetStart: 12, insetEnd: 12),
                  actionItem(
                    key: const ValueKey('action_export_markdown'),
                    icon: AetherIcons.article,
                    title: '导出 Markdown 大纲 (.md)',
                    subtitle: '保留多画布、任务复选框、代码、指标、标注与备注',
                    action: ImportExportAction.exportMarkdown,
                  ),
                  const AetherDivider(insetStart: 12, insetEnd: 12),
                  actionItem(
                    key: const ValueKey('action_export_xmind'),
                    icon: AetherIcons.download,
                    title: '导出通用导图包 (.xmind)',
                    subtitle: '保留多画布、主题层级、备注、任务与外框概要联系线',
                    action: ImportExportAction.exportXmind,
                  ),
                  const AetherDivider(insetStart: 12, insetEnd: 12),
                  actionItem(
                    key: const ValueKey('action_export_json'),
                    icon: AetherIcons.dataObject,
                    title: '导出完整 JSON 备份 (.json)',
                    subtitle: '完整保留样式、自由坐标、标注与配置，支持无损迁移',
                    action: ImportExportAction.exportJson,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '从外部文件导入',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            AetherCard(
              variant: AetherCardVariant.outlined,
              padding: const EdgeInsets.all(4),
              magneticHover: false,
              elevateOnHover: false,
              child: actionItem(
                key: const ValueKey('action_import_file'),
                icon: AetherIcons.fileOpen,
                title: '导入 .xmind / Markdown / JSON',
                subtitle: '支持常见导图文件 (.xmind)、标准 .md 大纲与 ExMind 备份',
                action: ImportExportAction.importFile,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '整库备份与历史',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            AetherCard(
              variant: AetherCardVariant.outlined,
              padding: const EdgeInsets.all(4),
              magneticHover: false,
              elevateOnHover: false,
              child: Column(
                children: [
                  actionItem(
                    key: const ValueKey('openProjectHistory'),
                    icon: AetherIcons.history,
                    title: '项目历史快照',
                    subtitle: '比较并恢复此前保存的版本',
                    action: ImportExportAction.openProjectHistory,
                  ),
                  actionItem(
                    key: const ValueKey('exportWorkspaceBackup'),
                    icon: AetherIcons.download,
                    title: '导出整库备份 (.zip)',
                    subtitle: '包含回收站项目和节点对话',
                    action: ImportExportAction.exportWorkspaceBackup,
                  ),
                  actionItem(
                    key: const ValueKey('restoreWorkspaceBackup'),
                    icon: AetherIcons.upload,
                    title: '恢复整库备份 (.zip)',
                    subtitle: '预览后选择合并或覆盖同 ID 项目',
                    action: ImportExportAction.restoreWorkspaceBackup,
                  ),
                ],
              ),
            ),
          ],
        ),
        ),
      );
    },
    footer: Builder(
      builder: (dialogCtx) => Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          AetherButton(
            label: '关闭',
            variant: AetherButtonVariant.text,
            tone: AetherTone.neutral,
            size: AetherControlSize.small,
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
        ],
      ),
    ),
  );
}
