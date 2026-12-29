import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

/// 居中快捷键速查浮层（保留画布上下文，按使用场景分组展示全站零冲突快捷键）。
class ShortcutsCheatsheetSheet extends StatelessWidget {
  const ShortcutsCheatsheetSheet({
    super.key,
    required this.onClose,
  });

  final VoidCallback onClose;

  static const List<({String group, List<({String keys, String desc})> items})>
      _sections = [
    (
      group: '节点编辑与排版',
      items: [
        (keys: '直接敲字符键', desc: '画布聚焦时直接打字覆盖原标题（可在设置中关闭，Esc 还原）'),
        (keys: '双击 / F2', desc: '进入画布行内编辑'),
        (keys: 'Tab（编辑态）', desc: '行内编辑提交并连续新建子节点'),
        (keys: 'Ctrl + Enter', desc: '行内编辑插入文本换行（兼容 Shift+Enter）'),
        (keys: 'Enter / Shift+Enter', desc: '编辑态提交 / 画布聚焦时下方或上方新建同级'),
        (keys: 'Esc', desc: '编辑态取消还原 / 关闭浮层 / 取消选中'),
        (keys: 'Insert / Ctrl+Shift+Enter', desc: '画布聚焦时新建子节点（继承样式）'),
        (keys: 'Ctrl + Shift + P', desc: '画布聚焦时插入父节点'),
        (keys: 'Tab / Shift+Tab', desc: '在画布、工具栏、侧栏与检视面板间切换焦点'),
        (keys: 'Ctrl + B / I / U', desc: '加粗 / 斜体 / 下划线（选中态批量 / 编辑态选区）'),
        (keys: 'Ctrl + Shift + X', desc: '删除线（选中态批量 / 编辑态选区）'),
        (keys: 'Ctrl + `', desc: '行内代码格式（选中态 / 编辑态选区）'),
        (keys: 'Ctrl + [ / ]', desc: '缩小 / 放大节点字号（兼容 Ctrl+Shift+< / >）'),
        (keys: 'Ctrl + Shift + Space', desc: '清除节点外观样式（保留正文与自由定位状态）'),
        (keys: 'Alt + ↑ / ↓', desc: '调整同级节点排序（样式随节点锁定不变色）'),
        (keys: 'Alt + Shift + ← / →', desc: '节点提级 / 降级（大纲层级移动）'),
        (keys: 'Shift + ↑ / ↓', desc: '连续扩展或收缩选中相邻同级节点'),
        (keys: 'Ctrl + D', desc: '克隆所选节点及分支副本'),
        (keys: 'Ctrl + Backspace', desc: '仅移除当前节点（子分支自动上提）'),
        (keys: 'Ctrl + Shift + 9 / Space', desc: '切换待办任务复选框 / 画布聚焦时快速勾选完成'),
        (keys: 'Ctrl + Alt + M', desc: '打开右侧详情并聚焦节点备注'),
      ],
    ),
    (
      group: '富内容节点与模板',
      items: [
        (keys: 'Ctrl + Shift + N', desc: '打开节点模板选择器（单节点 / 子树）'),
        (keys: 'Alt + E', desc: '收起收纳 / 展开图片、文件、清单等功能节点'),
        (keys: 'Alt + P', desc: '文件节点切换「文件卡片 ↔ 内容预览」'),
        (keys: 'Ctrl + V', desc: '智能粘贴：节点 / 截图图片 / 网页书签 / Markdown'),
        (keys: '拖入桌面文件 / 图片', desc: '悬停节点插为子节点，悬停空白处建自由图片/文件节点'),
        (keys: '双击空白画布', desc: '创建独立自由主题节点'),
        (keys: 'Alt + L / 拖连线手柄', desc: '将自由节点连接到上一级父节点'),
        (keys: 'Alt + Shift + L', desc: '断开节点与上一级连接（原地转为自由节点）'),
        (keys: '拖节点四边/四角', desc: '8 方向虚线框无闪烁缩放节点尺寸（双击手柄恢复默认宽度）'),
        (keys: 'Ctrl + Alt + C / V', desc: '样式格式刷：复制节点样式 / 批量粘贴样式'),
        (keys: 'Ctrl + Shift + R / B / S', desc: '添加跨分支联系线 / 节点外框 / 分支概要'),
      ],
    ),
    (
      group: '工作台侧栏与画布视图',
      items: [
        (keys: 'Ctrl + H', desc: '打开 / 关闭统一项目管理主页'),
        (keys: 'Ctrl + N', desc: '新建项目'),
        (keys: 'Ctrl + ,', desc: '打开偏好设置'),
        (keys: 'Ctrl + R', desc: '回到核心节点并居中视图'),
        (keys: 'Ctrl + Alt + F', desc: '切换沉浸画布模式（Esc 退出）'),
        (keys: 'Ctrl + Alt + /', desc: '收起全部二级分支'),
        (keys: 'Alt + Shift + 1~9', desc: '按指定层级（1~9 级）展开导图分支'),
        (keys: 'Alt + Shift + A', desc: '展开整张导图全部节点'),
        (keys: 'Ctrl + Shift + T', desc: '展开 / 收起左侧独立项目 Todo 悬浮侧栏'),
        (keys: 'Ctrl + Shift + E', desc: '打开导入 / 导出中心（高清 PNG / 复制图片 / .md / .json / .xmind）'),
        (keys: 'Ctrl + \\', desc: '展开 / 收起左侧全局导航栏（大纲 / AI / 资料）'),
        (keys: 'Ctrl + Shift + \\', desc: '展开 / 收起右侧样式与详情检视面板'),
        (keys: 'Ctrl + K', desc: '打开全局命令面板与搜索定位'),
        (keys: 'Ctrl + F', desc: '打开画布内轻量查找、筛选与批量替换条'),
        (keys: 'Ctrl + Shift + F', desc: '仅聚焦当前选中分支（再次按下退出）'),
        (keys: 'Ctrl + Shift + K', desc: '跨项目全局搜索'),
        (keys: 'Ctrl + /', desc: '折叠 / 展开选中节点的子分支'),
        (keys: 'Ctrl + 0 / 1 / + / -', desc: '适应屏幕 / 100% 缩放 / 放大 / 缩小'),
        (keys: 'Ctrl + M', desc: '显示 / 隐藏右下角画布小地图 (Minimap)'),
        (keys: '右键拖动 / 左键框选', desc: '鼠标平移画布 / 框选多节点批量编辑'),
        (keys: '单指拖空白 / 双指捏合', desc: '触屏平移画布 / 焦点锚定双指缩放（同步支持触控板捏合）'),
        (keys: '长按节点 / 长按空白', desc: '触屏呼出节点快捷菜单 / 画布菜单'),
        (keys: 'Ctrl + Z / Y', desc: '多步撤销 / 重做'),
      ],
    ),
  ];

  static final RegExp _trailingPlusPattern = RegExp(r'^(.*?)\s*\+\s*\+$');

  Widget _buildKeycaps(
    BuildContext context,
    String keys, {
    bool alignLeft = false,
  }) {
    final colors = AetherTheme.colorsOf(context);
    final parts = keys
        .split(' / ')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();

    Widget renderChord(String chord) {
      if (chord == '+') {
        return const AetherKbd('+', small: true);
      }
      final trailingPlus = _trailingPlusPattern.firstMatch(chord);
      if (trailingPlus != null) {
        final prefix = trailingPlus.group(1)?.trim() ?? '';
        return Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (prefix.isNotEmpty) AetherKbd(prefix, small: true),
            const AetherKbd('+', small: true),
          ],
        );
      }
      return AetherKbd(chord, small: true);
    }

    final wrap = Wrap(
      spacing: 5,
      runSpacing: 4,
      alignment: alignLeft ? WrapAlignment.start : WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0)
            Text(
              '/',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: colors.onSurfaceVariant.withValues(alpha: 0.65),
              ),
            ),
          renderChord(parts[i]),
        ],
      ],
    );

    if (alignLeft) return wrap;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: wrap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.07);
    final canvasBg = isDark ? colors.surface : colors.surfaceContainerLow;

    return Material(
      key: const ValueKey('shortcuts_cheatsheet_sheet'),
      color: canvasBg,
      child: Column(
        children: [
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: isDark ? colors.surfaceContainerLow : colors.surface,
              border: Border(bottom: BorderSide(color: hairline)),
            ),
            child: Row(
              children: [
                AetherIcon(
                  AetherIcons.keyboard,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '快捷键速查表',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                AetherIconButton(
                  key: const ValueKey('close_shortcuts_sheet_btn'),
                  icon: AetherIcons.close,
                  semanticLabel: '关闭快捷键速查表',
                  size: AetherControlSize.small,
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 520;
                return ListView(
                  padding: EdgeInsets.all(isNarrow ? 12 : 24),
                  children: [
                    for (final sec in _sections) ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 8),
                        child: Text(
                          sec.group,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: AetherCard(
                          variant: AetherCardVariant.outlined,
                          padding: EdgeInsets.zero,
                          magneticHover: false,
                          elevateOnHover: false,
                          child: Column(
                            children: [
                              for (var i = 0; i < sec.items.length; i++) ...[
                                if (i > 0)
                                  const AetherDivider(
                                    insetStart: 12,
                                    insetEnd: 12,
                                  ),
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isNarrow ? 12 : 14,
                                    vertical: 10,
                                  ),
                                  child: isNarrow
                                      ? Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              sec.items[i].desc,
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: colors.onSurface,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            _buildKeycaps(
                                              context,
                                              sec.items[i].keys,
                                              alignLeft: true,
                                            ),
                                          ],
                                        )
                                      : Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                sec.items[i].desc,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  color: colors.onSurface,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            _buildKeycaps(
                                              context,
                                              sec.items[i].keys,
                                            ),
                                          ],
                                        ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
