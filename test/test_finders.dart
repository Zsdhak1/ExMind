import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/ui/exmind_tooltip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 统一按悬停提示文案定位组件，兼容 [ExMindTooltip]、独立 [AetherTooltip] 与原生 [Tooltip]，
/// 且在 [ExMindTooltip] 内部嵌套 [AetherTooltip]/[Tooltip] 时避免重复命中。
Finder findExMindTooltip(String message) {
  return find.byElementPredicate((element) {
    final widget = element.widget;
    if (widget is ExMindTooltip) {
      if (widget.message == message) return true;
      final parsed = ExMindTooltip.splitShortcut(
        widget.message,
        explicitShortcut: widget.shortcut,
      );
      return parsed.label == message;
    }
    if (widget is AetherTooltip || widget is Tooltip) {
      if (element.findAncestorWidgetOfExactType<ExMindTooltip>() != null) {
        return false;
      }
      if (widget is AetherTooltip) {
        return widget.message == message ||
            (widget.shortcut != null &&
                '${widget.message} (${widget.shortcut})' == message);
      }
      if (widget is Tooltip) {
        return widget.message == message;
      }
    }
    return false;
  });
}
