import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:material_ui/material_ui.dart';

/// 命令式弹出与 AetherUI `AetherDialog` 视觉完全一致的模态对话框：
/// 使用 AetherSurfaceBox 材质、统一圆角与柔和弹簧感缩放进出场。
Future<T?> showExMindDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final colors = AetherTheme.colorsOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: colors.scrim.withValues(alpha: 0.42),
    transitionDuration: const Duration(milliseconds: 190),
    pageBuilder: (dialogContext, _, _) => builder(dialogContext),
    transitionBuilder: (_, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// 统一对齐 AetherDialog 规范的对话框容器（AetherSurfaceBox + 大圆角 + 标准化标题/正文/底栏）。
class ExMindDialog extends StatelessWidget {
  const ExMindDialog({
    super.key,
    this.title,
    this.titleText,
    required this.content,
    this.actions = const <Widget>[],
    this.width = 420,
    this.contentPadding = const EdgeInsets.fromLTRB(22, 14, 22, 16),
  });

  final Widget? title;
  final String? titleText;
  final Widget content;
  final List<Widget> actions;
  final double width;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final colors = theme.colors;
    final lab = AetherSurfaceLab.maybeOf(context);
    final radius = BorderRadius.circular(theme.shapes.lgIncreased);

    final Widget? headerWidget = title ??
        (titleText == null
            ? null
            : Text(
                titleText!,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
              ));

    return SafeArea(
      minimum: const EdgeInsets.all(16),
      child: Padding(
        padding: MediaQuery.viewInsetsOf(context),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: width,
              maxHeight: MediaQuery.sizeOf(context).height - 48,
            ),
            child: AetherSurfaceBox(
              lab: lab,
              borderRadius: radius,
              fill: colors.surfaceContainerHigh,
              borderColor: colors.outlineVariant,
              borderWidth: 1,
              elevation: 2,
              height: 1.8,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (headerWidget != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 20, 22, 0),
                        child: headerWidget,
                      ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: contentPadding,
                        child: content,
                      ),
                    ),
                    if (actions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          spacing: 8,
                          children: actions,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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
    width: width,
  );
  return res ?? false;
}
