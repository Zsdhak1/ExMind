import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

/// ExMind 统一悬停提示包装组件：
/// - 全面使用 AetherUI 原生 [AetherTooltip]（AetherSurfaceBox 表面材质、实测尺寸精准居中、
///   弹簧显隐、触控态自动抑制、默认优先在组件正上方弹出，以及独立快捷键键帽）。
/// - 自动识别文末标准快捷键（如 `撤销 (Ctrl+Z)` / `添加子节点 (Tab)`），将其拆分为提示文案与
///   [AetherTooltip.shortcut] 键帽徽章；不会误拆 Markdown 语法说明或中文括号补充说明。
/// - 多行长详情（包含 `\n`，例如节点下方 AI Harness 状态胶囊）同样直接交由 [AetherTooltip]
///   以 `maxLines: null`、`maxWidth: 360` 渲染，不再回退到原生 Material [Tooltip]；
///   独立弹窗路由（无 `AetherOverlayHost`）也可直接由 `AetherTooltip` 安全承载。
class ExMindTooltip extends StatelessWidget {
  const ExMindTooltip({
    super.key,
    required this.message,
    required this.child,
    this.shortcut,
    this.preferAbove = true,
    this.placement,
    this.maxWidth,
    this.maxLines,
    this.delay = const Duration(milliseconds: 280),
  });

  final String message;
  final Widget child;
  final String? shortcut;
  final bool preferAbove;
  final AetherTooltipPlacement? placement;
  final double? maxWidth;
  final int? maxLines;
  final Duration delay;

  static final RegExp _trailingShortcutPattern = RegExp(
    r'^(.*?)\s*\(((?:(?:Ctrl|Alt|Shift|Cmd|Meta)\+)*(?:[A-Z0-9]|Tab|Enter|Esc|Escape|Del|Delete|Backspace|Space|F\d{1,2}|[+\\-]))\)$',
  );

  /// 将文末的 `(Ctrl+Z)` 等快捷键拆分为 `(提示文本, 快捷键)`。
  static ({String label, String? shortcut}) splitShortcut(
    String rawMessage, {
    String? explicitShortcut,
  }) {
    if (explicitShortcut != null && explicitShortcut.trim().isNotEmpty) {
      return (label: rawMessage, shortcut: explicitShortcut.trim());
    }
    if (rawMessage.contains('\n')) {
      return (label: rawMessage, shortcut: null);
    }
    final match = _trailingShortcutPattern.firstMatch(rawMessage.trim());
    if (match == null) {
      return (label: rawMessage, shortcut: null);
    }
    final label = match.group(1)?.trim() ?? '';
    final keycap = match.group(2)?.trim();
    if (label.isEmpty || keycap == null || keycap.isEmpty) {
      return (label: rawMessage, shortcut: null);
    }
    return (label: label, shortcut: keycap);
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return child;

    final hasAetherTheme =
        context.findAncestorWidgetOfExactType<AetherTheme>() != null;
    if (hasAetherTheme) {
      final isMultiline = trimmed.contains('\n');
      final parsed = splitShortcut(trimmed, explicitShortcut: shortcut);
      return AetherTooltip(
        message: parsed.label,
        shortcut: parsed.shortcut,
        preferAbove: preferAbove,
        placement: placement,
        maxWidth: maxWidth ?? (isMultiline ? 360 : 280),
        maxLines: maxLines ?? (isMultiline ? null : 2),
        delay: delay,
        child: child,
      );
    }

    final fallbackMessage = (shortcut != null && shortcut!.trim().isNotEmpty)
        ? '$trimmed (${shortcut!.trim()})'
        : trimmed;
    return Tooltip(
      message: fallbackMessage,
      preferBelow: !preferAbove,
      waitDuration: delay,
      child: child,
    );
  }
}
