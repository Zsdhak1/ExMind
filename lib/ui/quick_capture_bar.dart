import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart' show HardwareKeyboard, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../models/mind_node.dart';
import '../services/quick_capture_classifier.dart';
import '../state/mind_map_controller.dart';

/// 轻量浮动快速捕获栏（匹配桌面顶部居中悬浮浮条与无头托盘捕获浮层）：
/// - 输入或粘贴内容时实时自动识别 `NodeKind`（书签 / 清单 / 代码 / 图片 / 文件 / 主题）
/// - 支持一键覆写节点类型
/// - 按 `Enter` 立即写入收集箱并关闭，`Shift+Enter` 换行，`Esc` 取消关闭
class QuickCaptureBar extends StatefulWidget {
  const QuickCaptureBar({
    super.key,
    required this.controller,
    required this.onDismiss,
    this.captureSource = 'windows',
    this.onSaved,
  });

  final MindMapController controller;
  final VoidCallback onDismiss;
  final String captureSource;
  final ValueChanged<MindNode>? onSaved;

  @override
  State<QuickCaptureBar> createState() => _QuickCaptureBarState();
}

class _QuickCaptureBarState extends State<QuickCaptureBar> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  NodeKind? _overrideKind;
  NodeKind _detectedKind = NodeKind.topic;
  bool _saving = false;

  static const List<NodeKind> _overrideChoices = <NodeKind>[
    NodeKind.topic,
    NodeKind.link,
    NodeKind.checklist,
    NodeKind.code,
    NodeKind.image,
    NodeKind.file,
  ];

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onInputChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _textController.removeListener(_onInputChanged);
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final draft = QuickCaptureClassifier.classify(_textController.text);
    if (draft.detectedKind != _detectedKind) {
      setState(() => _detectedKind = draft.detectedKind);
    }
  }

  NodeKind get _effectiveKind => _overrideKind ?? _detectedKind;

  Future<void> _submit() async {
    if (_saving) return;
    final raw = _textController.text.trim();
    if (raw.isEmpty) {
      widget.onDismiss();
      return;
    }
    setState(() => _saving = true);
    try {
      final created = await widget.controller.captureToInbox(
        content: raw,
        overrideKind: _overrideKind,
        source: widget.captureSource,
      );
      if (!mounted) return;
      if (created != null) {
        widget.onSaved?.call(created);
      }
      _textController.clear();
      _overrideKind = null;
      widget.onDismiss();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onDismiss();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (!HardwareKeyboard.instance.isShiftPressed) {
        unawaited(_submit());
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  static String _shortKindLabel(NodeKind kind) => switch (kind) {
        NodeKind.topic => '主题',
        NodeKind.link => '书签',
        NodeKind.checklist => '清单',
        NodeKind.code => '代码',
        NodeKind.image => '图片',
        NodeKind.file => '文件',
        NodeKind.metric => '指标',
        NodeKind.callout => '标注',
      };

  static AetherIcons _kindIcon(NodeKind kind) => switch (kind) {
        NodeKind.link => AetherIcons.link,
        NodeKind.checklist => AetherIcons.checkBox,
        NodeKind.code => AetherIcons.code,
        NodeKind.image => AetherIcons.image,
        NodeKind.file => AetherIcons.attachFile,
        _ => AetherIcons.article,
      };

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    final activeKind = _effectiveKind;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Material(
        key: const ValueKey('quick_capture_bar'),
        color: colors.surfaceContainerLowest,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.85),
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AetherIcon(
                      AetherIcons.bolt,
                      size: 18,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Focus(
                        onKeyEvent: _handleKeyEvent,
                        child: TextField(
                          key: const ValueKey('quick_capture_input'),
                          controller: _textController,
                          focusNode: _focusNode,
                          autofocus: true,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => unawaited(_submit()),
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: colors.onSurface,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: '输入想法、粘贴网址、清单或代码片段...',
                            hintStyle: TextStyle(
                              fontSize: 14,
                              color: colors.onSurfaceVariant,
                            ),
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 4),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AetherIconButton(
                      key: const ValueKey('quick_capture_close_btn'),
                      icon: AetherIcons.close,
                      semanticLabel: '关闭快速捕获',
                      size: AetherControlSize.small,
                      onPressed: widget.onDismiss,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(
                  height: 1,
                  color: colors.outlineVariant.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Container(
                      key: ValueKey('quick_capture_detected_${activeKind.name}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(
                          alpha: isDark ? 0.45 : 0.75,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AetherIcon(
                            _kindIcon(activeKind),
                            size: 13,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _shortKindLabel(activeKind),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      height: 16,
                      width: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 8),
                      color: colors.outlineVariant.withValues(alpha: 0.7),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final kind in _overrideChoices) ...[
                              _KindOverridePill(
                                key: ValueKey(
                                  'quick_capture_kind_${kind.name}',
                                ),
                                label: _shortKindLabel(kind),
                                selected: activeKind == kind,
                                onTap: () => setState(() {
                                  _overrideKind =
                                      _overrideKind == kind ? null : kind;
                                }),
                              ),
                              const SizedBox(width: 4),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AetherButton(
                      key: const ValueKey('quick_capture_save_btn'),
                      label: _saving ? '保存中...' : '存入收集箱 (Enter)',
                      variant: AetherButtonVariant.filled,
                      size: AetherControlSize.small,
                      onPressed: _saving ? null : () => unawaited(_submit()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _KindOverridePill extends StatelessWidget {
  const _KindOverridePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return Material(
      color: selected ? colors.surfaceContainerHigh : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? colors.onSurface : colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// 无头托盘模式专用的轻量捕获壳层：仅挂载 `QuickCaptureBar`，绝不挂载 `WorkbenchPage`。
class QuickCaptureHeadlessShell extends StatelessWidget {
  const QuickCaptureHeadlessShell({
    super.key,
    required this.controller,
    required this.onDismiss,
  });

  final MindMapController controller;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('headless_quick_capture_shell'),
      backgroundColor: Colors.transparent,
      body: AetherOverlayHost(
        toastAdaptToMobile: false,
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: QuickCaptureBar(
                controller: controller,
                captureSource: 'windows',
                onDismiss: onDismiss,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
