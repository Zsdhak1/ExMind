import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

enum ImportExportAction {
  exportPng,
  copyPng,
  exportMarkdown,
  exportJson,
  importFile,
}

/// 居中轻量「导入 / 导出中心」弹窗：一键导出高清图片、复制图片、Markdown、JSON 及导入 .xmind / .md / .json。
Future<ImportExportAction?> showImportExportDialog(
  BuildContext context, {
  required String projectName,
}) {
  return showAetherDialog<ImportExportAction>(
    context: context,
    width: 460,
    header: Builder(
      builder: (dialogCtx) {
        final colors = AetherTheme.colorsOf(dialogCtx);
        final scheme = colors.scheme;
        return Row(
          children: [
            Expanded(
              child: Text(
                '导入与导出',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
            ),
            Text(
              projectName,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        );
      },
    ),
    builder: (dialogCtx) {
      final colors = AetherTheme.colorsOf(dialogCtx);
      final scheme = colors.scheme;
      final isDark = scheme.brightness == Brightness.dark;
      final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.09);

      Widget tile({
        required Key key,
        required AetherIconName icon,
        required String title,
        required String subtitle,
        required ImportExportAction action,
      }) {
        return InkWell(
          key: key,
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.of(dialogCtx).pop(action),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: hairline),
            ),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(
                      alpha: isDark ? 0.08 : 0.05,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: AetherIcon(icon, size: 16, color: scheme.onSurface),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                AetherIcon(
                  AetherIcons.chevronRight,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        );
      }

      return Column(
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
          tile(
            key: const ValueKey('action_export_png'),
            icon: AetherIcons.gridView,
            title: '导出高清 PNG 图片',
            subtitle: '2x 清晰度完整渲染全图（含外框、概要与联系线）',
            action: ImportExportAction.exportPng,
          ),
          const SizedBox(height: 8),
          tile(
            key: const ValueKey('action_copy_png'),
            icon: AetherIcons.contentCopy,
            title: '复制高清图片到剪贴板',
            subtitle: '生成高清导图并直接粘贴至微信、飞书或文档',
            action: ImportExportAction.copyPng,
          ),
          const SizedBox(height: 8),
          tile(
            key: const ValueKey('action_export_markdown'),
            icon: AetherIcons.article,
            title: '导出 Markdown 大纲 (.md)',
            subtitle: '保留层级结构、任务复选框、备注与链接',
            action: ImportExportAction.exportMarkdown,
          ),
          const SizedBox(height: 8),
          tile(
            key: const ValueKey('action_export_json'),
            icon: AetherIcons.download,
            title: '导出完整 JSON 备份 (.json)',
            subtitle: '完整保留样式、自由坐标、标注与配置，支持无损迁移',
            action: ImportExportAction.exportJson,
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
          tile(
            key: const ValueKey('action_import_file'),
            icon: AetherIcons.folderOpen,
            title: '导入 .xmind / Markdown / JSON',
            subtitle: '支持 XMind 2020+、XMind 8、标准 .md 大纲与 ExMind 备份',
            action: ImportExportAction.importFile,
          ),
        ],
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
