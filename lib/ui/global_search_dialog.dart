import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/global_search_service.dart';
import '../state/mind_map_controller.dart';

Future<GlobalSearchHit?> showGlobalSearchDialog(
  BuildContext context, {
  required MindMapController controller,
  String initialQuery = '',
}) {
  return showAetherDialog<GlobalSearchHit>(
    context: context,
    width: 620,
    adaptToBottomSheet: true,
    builder: (_) => GlobalSearchDialog(
      key: const ValueKey('global_search_dialog'),
      controller: controller,
      initialQuery: initialQuery,
    ),
  );
}

class GlobalSearchDialog extends StatefulWidget {
  const GlobalSearchDialog({
    super.key,
    required this.controller,
    this.initialQuery = '',
  });

  final MindMapController controller;
  final String initialQuery;

  @override
  State<GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<GlobalSearchDialog> {
  static const _labels = {
    GlobalSearchFilter.all: '全部',
    GlobalSearchFilter.titles: '标题',
    GlobalSearchFilter.notes: '备注',
    GlobalSearchFilter.tasks: '待办',
    GlobalSearchFilter.files: '文件',
  };

  final _input = AetherTextFieldController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _timer;
  int _requestSeq = 0;
  int _selected = 0;
  var _filter = GlobalSearchFilter.all;
  List<GlobalSearchHit> _hits = [];
  List<GlobalKey> _keys = [];
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_handleInputKey);
    _input.text = widget.initialQuery;
    if (_input.text.trim().isNotEmpty) _schedule(immediate: true);
  }

  @override
  void dispose() {
    _requestSeq++;
    FocusManager.instance.removeEarlyKeyEventHandler(_handleInputKey);
    _timer?.cancel();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _schedule({bool immediate = false}) {
    _timer?.cancel();
    // 在防抖开始前使旧请求失效，包括清空输入的情况。
    final seq = ++_requestSeq;
    final query = _input.text.trim();
    setState(() {
      _selected = 0;
      _hits = [];
      _failed = false;
      _busy = query.isNotEmpty;
    });
    if (!_busy) return;
    if (immediate) {
      unawaited(_search(seq, query));
    } else {
      _timer = Timer(
        const Duration(milliseconds: 160),
        () => _search(seq, query),
      );
    }
  }

  Future<void> _search(int seq, String query) async {
    try {
      final results = await GlobalSearchService.searchAllProjects(
        controller: widget.controller,
        query: query,
        filter: _filter,
        isCancelled: () => !mounted || seq != _requestSeq,
      );
      if (!mounted || seq != _requestSeq) return;
      // 按各项目最佳命中的排名分组，键盘和列表共用同一顺序。
      final groups = <String, List<GlobalSearchHit>>{};
      for (final hit in results) {
        (groups[hit.projectId] ??= []).add(hit);
      }
      setState(() {
        _busy = false;
        _hits = groups.values.expand((group) => group).toList();
        _keys = List.generate(_hits.length, (_) => GlobalKey());
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  // 输入框自身会消费 Escape，焦点在输入框时优先处理对话框快捷键。
  KeyEventResult _handleInputKey(KeyEvent event) {
    if (!_focus.hasFocus || ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    return _onKey(_focus, event);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_input.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
    } else if (_hits.isEmpty) {
      return KeyEventResult.ignored;
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      Navigator.of(context).pop(_hits[_selected]);
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final delta = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(
        () => _selected = (_selected + delta).clamp(0, _hits.length - 1),
      );
      final row = _keys[_selected].currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: 0.5);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onKeyEvent: _onKey,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.62,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    '跨项目全局搜索',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AetherTheme.of(context).colors.onSurface,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    '${_hits.length} 条',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: AetherTheme.of(context).colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                AetherIconButton(
                  icon: AetherIcons.close,
                  semanticLabel: '关闭搜索',
                  size: AetherControlSize.small,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AetherTextField(
              key: const ValueKey('global_search_input'),
              controller: _input,
              focusNode: _focus,
              autofocus: true,
              clearable: true,
              leadingIcon: AetherIcons.search,
              hintText: '搜索所有项目的节点内容',
              onChanged: (_) => _schedule(),
              onSubmitted: (_) {
                if (_hits.isNotEmpty) {
                  Navigator.of(context).pop(_hits[_selected]);
                }
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final f in GlobalSearchFilter.values)
                  AetherTag(
                    key: ValueKey('global_search_filter_${f.name}'),
                    label: _labels[f]!,
                    size: AetherControlSize.small,
                    checked: f == _filter,
                    showCheckmark: false,
                    onChanged: (_) {
                      _filter = f;
                      _schedule(immediate: true);
                      _focus.requestFocus();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const AetherDivider(),
            Expanded(child: _results()),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    if (_busy) return const Center(child: Text('搜索中…'));
    if (_input.text.trim().isEmpty) {
      return const Center(child: Text('输入关键词，查找项目中的内容'));
    }
    if (_hits.isEmpty) {
      return SingleChildScrollView(
        child: AetherEmptyState(
          title: _failed ? '搜索失败' : '没有找到匹配内容',
          description: _failed ? '请稍后重试' : '试试其他关键词或筛选条件',
        ),
      );
    }
    return SingleChildScrollView(
      controller: _scroll,
      child: Column(
        children: [
          for (var i = 0; i < _hits.length; i++) ...[
            if (i == 0 || _hits[i].projectId != _hits[i - 1].projectId)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _hits[i].projectName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AetherTheme.of(context).colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (_hits[i].isActiveProject)
                      const AetherTag(
                        label: '当前项目',
                        size: AetherControlSize.small,
                        outlined: true,
                        tone: AetherTone.primary,
                      ),
                  ],
                ),
              ),
            _row(i),
          ],
        ],
      ),
    );
  }

  Widget _row(int index) {
    final hit = _hits[index];
    final colors = AetherTheme.of(context).colors;
    final text = hit.snippet;
    final isExactTitleHit =
        hit.fieldLabel == '标题' && hit.snippet == hit.nodeTitle;
    final highlighted = TextSpan(
      children: [
        TextSpan(text: text.substring(0, hit.matchStart)),
        TextSpan(
          text: text.substring(hit.matchStart, hit.matchEnd),
          style: TextStyle(
            color: colors.primary,
            fontWeight: FontWeight.w600,
            backgroundColor: colors.primary.withValues(alpha: 0.16),
          ),
        ),
        TextSpan(text: text.substring(hit.matchEnd)),
      ],
    );
    return Semantics(
      key: _keys[index],
      selected: index == _selected,
      button: true,
      child: Material(
        color: index == _selected
            ? colors.onSurface.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).pop(hit),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: isExactTitleHit
                          ? Text.rich(
                              highlighted,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            )
                          : Text(
                              hit.nodeTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: AetherTag(
                        label: hit.sheetTitle,
                        size: AetherControlSize.small,
                        outlined: true,
                      ),
                    ),
                    const SizedBox(width: 4),
                    AetherTag(
                      label: hit.fieldLabel,
                      size: AetherControlSize.small,
                      outlined: true,
                    ),
                  ],
                ),
                if (!isExactTitleHit) ...[
                  const SizedBox(height: 4),
                  Text.rich(
                    highlighted,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
