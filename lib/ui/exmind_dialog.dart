import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

/// 统一单行文本输入弹窗（基于官方 `showAetherDialog` + `AetherTextField.autofocus`）。
Future<String?> showExMindPromptDialog({
  required BuildContext context,
  required String title,
  String initialValue = '',
  String? label,
  String? hintText,
  String? helperText,
  String cancelLabel = '取消',
  String confirmLabel = '确定',
  double width = 380,
}) {
  return showAetherDialog<String>(
    context: context,
    width: width,
    adaptToBottomSheet: true,
    header: Text(title),
    builder: (_) => _ExMindPromptDialogBody(
      initialValue: initialValue,
      label: label,
      hintText: hintText,
      helperText: helperText,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
    ),
  );
}

class _ExMindPromptDialogBody extends StatefulWidget {
  const _ExMindPromptDialogBody({
    required this.initialValue,
    required this.label,
    required this.hintText,
    required this.helperText,
    required this.cancelLabel,
    required this.confirmLabel,
  });

  final String initialValue;
  final String? label;
  final String? hintText;
  final String? helperText;
  final String cancelLabel;
  final String confirmLabel;

  @override
  State<_ExMindPromptDialogBody> createState() =>
      _ExMindPromptDialogBodyState();
}

class _ExMindPromptDialogBodyState extends State<_ExMindPromptDialogBody> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialValue);

  @override
  void initState() {
    super.initState();
    if (_ctrl.text.isNotEmpty) {
      _ctrl.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _ctrl.text.length,
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_ctrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        AetherTextField(
          controller: _ctrl,
          autofocus: true,
          label: widget.label,
          hintText: widget.hintText,
          helperText: widget.helperText,
          clearOnEscape: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: widget.cancelLabel,
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
            AetherButton(
              label: widget.confirmLabel,
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}

/// 统一二次确认弹窗（直接代理官方 `showAetherConfirmDialog`，支持危险态红按钮）。
Future<bool> showExMindConfirmDialog({
  required BuildContext context,
  required String title,
  required Widget content,
  String cancelLabel = '取消',
  String confirmLabel = '确定',
  bool destructive = false,
  double width = 420,
}) async {
  final res = await showAetherConfirmDialog(
    context: context,
    title: title,
    body: content,
    cancelText: cancelLabel,
    confirmText: confirmLabel,
    destructive: destructive,
    adaptToBottomSheet: true,
    width: width,
  );
  return res ?? false;
}
