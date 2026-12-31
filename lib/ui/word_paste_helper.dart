import 'dart:async';
import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/rich_clipboard_service.dart';
import '../services/word_markdown_converter.dart';

/// 从系统剪贴板读取 Word / 富文本 / 公式并转换为 Markdown 后插入控制器选区。
/// 当 [rawPlainText] 为 `true` 时，跳过转换直接粘贴纯文本（对应 `Ctrl+Shift+V`）。
Future<WordConversionResult?> pasteWordAwareIntoController(
  TextEditingController controller, {
  VoidCallback? onAfterChange,
  BuildContext? toastContext,
  bool rawPlainText = false,
}) async {
  String insertText;
  WordConversionResult? result;

  if (rawPlainText) {
    final payload = await RichClipboardService.instance.read();
    insertText = payload.plainText ?? '';
    result = WordConversionResult(
      markdown: insertText,
      converted: false,
      hasMath: false,
    );
  } else {
    final payload = await RichClipboardService.instance.read();
    result = WordMarkdownConverter.convert(payload);
    insertText = result.markdown;
  }

  if (insertText.isEmpty) return result;

  final value = controller.value;
  final text = value.text;
  final sel = value.selection;
  final start = sel.isValid
      ? math.min(sel.start, sel.end).clamp(0, text.length)
      : text.length;
  final end = sel.isValid
      ? math.max(sel.start, sel.end).clamp(0, text.length)
      : text.length;

  final nextText =
      '${text.substring(0, start)}$insertText${text.substring(end)}';
  controller.value = TextEditingValue(
    text: nextText,
    selection: TextSelection.collapsed(offset: start + insertText.length),
    composing: TextRange.empty,
  );
  onAfterChange?.call();

  if (result.converted && toastContext != null && toastContext.mounted) {
    try {
      AetherToastManager.of(toastContext).show(
        result.hasMath
            ? '已将 Word 公式/富文本转为 Markdown 粘贴'
            : '已将富文本格式转为 Markdown 粘贴',
        tone: AetherFeedbackTone.success,
      );
    } catch (_) {
      // 独立预览或单元测试未挂载 ToastManager 时忽略提示
    }
  }

  return result;
}

/// 包装任意 `TextField` / `AetherTextField` / `AetherTextArea`：
/// - 拦截 `Ctrl+V` / `Cmd+V` 自动将 Word 公式与富文本转换为 Markdown 粘贴；
/// - 拦截 `Ctrl+Shift+V` / `Cmd+Shift+V` 直接按纯文本原文粘贴；
/// - 输入法组词期间严格放行按键，不影响 IME 体验。
class WordSmartPasteShortcut extends StatelessWidget {
  const WordSmartPasteShortcut({
    super.key,
    required this.controller,
    required this.child,
    this.onAfterChange,
  });

  final TextEditingController controller;
  final Widget child;
  final VoidCallback? onAfterChange;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final composing = controller.value.composing;
        if (composing.isValid && !composing.isCollapsed) {
          return KeyEventResult.ignored;
        }
        final hw = HardwareKeyboard.instance;
        final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
        if (!isPrimaryMod || hw.isAltPressed) return KeyEventResult.ignored;
        if (event.logicalKey != LogicalKeyboardKey.keyV) {
          return KeyEventResult.ignored;
        }
        unawaited(
          pasteWordAwareIntoController(
            controller,
            onAfterChange: onAfterChange,
            toastContext: context,
            rawPlainText: hw.isShiftPressed,
          ),
        );
        return KeyEventResult.handled;
      },
      child: child,
    );
  }
}
