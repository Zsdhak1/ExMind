import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';

/// 画布右上角轻量查找、筛选与替换悬浮条（Ctrl+F 呼出，Esc 关闭，不遮挡中心导图）。
class CanvasFindBar extends StatefulWidget {
  const CanvasFindBar({
    super.key,
    required this.controller,
    required this.onJumpToNode,
    required this.onClose,
    required this.onReplacedToast,
  });

  final MindMapController controller;
  final ValueChanged<String> onJumpToNode;
  final VoidCallback onClose;
  final ValueChanged<String> onReplacedToast;

  @override
  State<CanvasFindBar> createState() => _CanvasFindBarState();
}

class _CanvasFindBarState extends State<CanvasFindBar> {
  final TextEditingController _queryCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  final FocusNode _queryFocus = FocusNode();

  CanvasNodeFilter _filter = CanvasNodeFilter.all;
  bool _showReplace = false;
  List<String> _matches = const <String>[];
  int _activeIndex = -1;

  @override
  void initState() {
    super.initState();
    _queryCtrl.addListener(_recomputeMatches);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _queryFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    widget.controller.clearSearchHighlights();
    _queryCtrl.dispose();
    _replaceCtrl.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  bool get _hasActiveCriteria =>
      _queryCtrl.text.trim().isNotEmpty || _filter != CanvasNodeFilter.all;

  void _recomputeMatches({bool jumpToActive = true}) {
    if (!_hasActiveCriteria) {
      setState(() {
        _matches = const <String>[];
        _activeIndex = -1;
      });
      widget.controller.clearSearchHighlights();
      return;
    }

    final found = widget.controller.findMatchingNodeIds(
      _queryCtrl.text,
      filter: _filter,
    );
    var nextIdx = _activeIndex;
    if (found.isEmpty) {
      nextIdx = -1;
    } else if (nextIdx < 0 || nextIdx >= found.length) {
      nextIdx = 0;
    }
    setState(() {
      _matches = found;
      _activeIndex = nextIdx;
    });
    final activeId = nextIdx >= 0 ? found[nextIdx] : null;
    widget.controller.setSearchHighlights(
      found.toSet(),
      activeId: activeId,
    );
    if (jumpToActive && activeId != null) {
      widget.onJumpToNode(activeId);
    }
  }

  void _stepMatch(int delta) {
    if (_matches.isEmpty) return;
    final nextIdx = (_activeIndex + delta) % _matches.length;
    final normalized = nextIdx < 0 ? nextIdx + _matches.length : nextIdx;
    setState(() => _activeIndex = normalized);
    final activeId = _matches[normalized];
    widget.controller.setSearchHighlights(
      _matches.toSet(),
      activeId: activeId,
    );
    widget.onJumpToNode(activeId);
  }

  void _replaceCurrent() {
    final q = _queryCtrl.text;
    if (q.isEmpty || _activeIndex < 0 || _activeIndex >= _matches.length) {
      return;
    }
    final targetId = _matches[_activeIndex];
    if (widget.controller.replaceInNodeTitle(targetId, q, _replaceCtrl.text)) {
      widget.onReplacedToast('已替换当前节点文字');
      _recomputeMatches(jumpToActive: true);
    }
  }

  void _replaceAll() {
    final q = _queryCtrl.text;
    if (q.isEmpty) return;
    final count = widget.controller.replaceAllInTitles(
      q,
      _replaceCtrl.text,
      filter: _filter,
    );
    if (count > 0) {
      widget.onReplacedToast('已批量替换 $count 个节点（Ctrl+Z 可一步撤销）');
      _recomputeMatches(jumpToActive: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.09);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Material(
        key: const ValueKey('canvas_find_bar'),
        color: isDark
            ? const Color(0xFF1C2029).withValues(alpha: 0.96)
            : Colors.white.withValues(alpha: 0.98),
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.42 : 0.14),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 344,
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: hairline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 第一行：搜索输入 + 计数 + 上/下一个 + 替换展开 + 关闭
              Row(
                children: [
                  AetherIcon(
                    AetherIcons.search,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Focus(
                      onKeyEvent: (_, event) {
                        if (event is KeyDownEvent) {
                          if (event.logicalKey == LogicalKeyboardKey.escape) {
                            widget.onClose();
                            return KeyEventResult.handled;
                          }
                          if (event.logicalKey == LogicalKeyboardKey.enter ||
                              event.logicalKey ==
                                  LogicalKeyboardKey.numpadEnter) {
                            final shift = HardwareKeyboard.instance.isShiftPressed;
                            _stepMatch(shift ? -1 : 1);
                            return KeyEventResult.handled;
                          }
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        key: const ValueKey('canvas_find_input'),
                        controller: _queryCtrl,
                        focusNode: _queryFocus,
                        style: TextStyle(fontSize: 13, color: colors.onSurface),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '查找节点标题或备注...',
                          hintStyle: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant
                                .withValues(alpha: 0.72),
                          ),
                          border: InputBorder.none,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 4),
                        ),
                      ),
                    ),
                  ),
                  if (_hasActiveCriteria)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        key: const ValueKey('canvas_find_counter'),
                        _matches.isEmpty
                            ? '0/0'
                            : '${_activeIndex + 1}/${_matches.length}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _matches.isEmpty
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  _TinyBarBtn(
                    key: const ValueKey('canvas_find_prev_btn'),
                    tooltip: '上一个 (Shift+Enter)',
                    icon: AetherIcons.expandLess,
                    onTap: _matches.isEmpty ? null : () => _stepMatch(-1),
                  ),
                  _TinyBarBtn(
                    key: const ValueKey('canvas_find_next_btn'),
                    tooltip: '下一个 (Enter)',
                    icon: AetherIcons.expandMore,
                    onTap: _matches.isEmpty ? null : () => _stepMatch(1),
                  ),
                  _TinyBarBtn(
                    key: const ValueKey('canvas_toggle_replace_btn'),
                    tooltip: _showReplace ? '收起替换' : '展开替换',
                    icon: AetherIcons.swapHoriz,
                    active: _showReplace,
                    onTap: () => setState(() => _showReplace = !_showReplace),
                  ),
                  _TinyBarBtn(
                    key: const ValueKey('canvas_find_close_btn'),
                    tooltip: '关闭 (Esc)',
                    icon: AetherIcons.close,
                    onTap: widget.onClose,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // 第二行：类型与状态快筛芯片
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in const <(CanvasNodeFilter, String)>[
                      (CanvasNodeFilter.all, '全部'),
                      (CanvasNodeFilter.undoneTasks, '未完成'),
                      (CanvasNodeFilter.deliverables, '交付物'),
                      (CanvasNodeFilter.media, '图片/文件'),
                      (CanvasNodeFilter.floating, '自由节点'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: GestureDetector(
                          key: ValueKey('canvas_filter_${entry.$1.name}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            setState(() => _filter = entry.$1);
                            _recomputeMatches(jumpToActive: true);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: _filter == entry.$1
                                  ? scheme.primary.withValues(
                                      alpha: isDark ? 0.24 : 0.12,
                                    )
                                  : scheme.onSurface.withValues(
                                      alpha: isDark ? 0.06 : 0.05,
                                    ),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: _filter == entry.$1
                                    ? scheme.primary.withValues(alpha: 0.45)
                                    : Colors.transparent,
                              ),
                            ),
                            child: Text(
                              entry.$2,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: _filter == entry.$1
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: _filter == entry.$1
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              // 第三行（可选展开）：替换输入 + 单个替换 / 全部替换
              if (_showReplace) ...[
                const SizedBox(height: 6),
                Divider(height: 1, color: hairline),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('canvas_replace_input'),
                        controller: _replaceCtrl,
                        style: TextStyle(fontSize: 12.5, color: colors.onSurface),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: '替换为...',
                          hintStyle: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant
                                .withValues(alpha: 0.7),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: BorderSide(color: hairline),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      key: const ValueKey('canvas_replace_one_btn'),
                      onPressed: _matches.isEmpty || _queryCtrl.text.isEmpty
                          ? null
                          : _replaceCurrent,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('替换', style: TextStyle(fontSize: 12)),
                    ),
                    FilledButton.tonal(
                      key: const ValueKey('canvas_replace_all_btn'),
                      onPressed: _matches.isEmpty || _queryCtrl.text.isEmpty
                          ? null
                          : _replaceAll,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('全部', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TinyBarBtn extends StatelessWidget {
  const _TinyBarBtn({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final String tooltip;
  final AetherIconName icon;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return ExMindTooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? scheme.primary.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: AetherIcon(
            icon,
            size: 14,
            color: active
                ? scheme.primary
                : (enabled
                    ? scheme.onSurfaceVariant
                    : scheme.onSurfaceVariant.withValues(alpha: 0.35)),
          ),
        ),
      ),
    );
  }
}

/// 专注当前分支（Drill Down）顶部居中面包屑导航条：支持点击任意上级跳转或一键退出全图。
class DrillDownBreadcrumbBar extends StatelessWidget {
  const DrillDownBreadcrumbBar({
    super.key,
    required this.breadcrumb,
    required this.onSelectAncestor,
    required this.onExit,
  });

  final List<MindNode> breadcrumb;
  final ValueChanged<String> onSelectAncestor;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    return Container(
      key: const ValueKey('drill_down_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1F2430).withValues(alpha: 0.94)
            : Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.32),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.10),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AetherIcon(
            AetherIcons.fullscreen,
            size: 14,
            color: scheme.primary,
          ),
          const SizedBox(width: 6),
          for (var i = 0; i < breadcrumb.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '›',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: i == breadcrumb.length - 1
                  ? null
                  : () => onSelectAncestor(breadcrumb[i].id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(
                  breadcrumb[i].title.replaceAll('\n', ' ').trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: i == breadcrumb.length - 1
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: i == breadcrumb.length - 1
                        ? scheme.onSurface
                        : scheme.primary,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 10),
          GestureDetector(
            key: const ValueKey('exit_drill_down_btn'),
            behavior: HitTestBehavior.opaque,
            onTap: onExit,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.07),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '返回全图 (Esc)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
