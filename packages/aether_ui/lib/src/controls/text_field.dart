part of 'controls.dart';

/// Compatible with the native editor. The shake command never changes the
/// editing value, selection or IME composing range.
class AetherTextFieldController extends TextEditingController {
  AetherTextFieldController({super.text});
  final _shake = ValueNotifier(0);
  void shake() {
    _shake.value++;
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }
}

class AetherTextField extends StatefulWidget {
  const AetherTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.initialValue,
    this.label,
    this.helperText,
    this.errorText,
    this.hintText,
    this.semanticLabel,
    this.prefix,
    this.suffix,
    this.leadingIcon,
    this.trailingIcon,
    this.clearable = false,
    this.password = false,
    this.showCounter = false,
    this.maxLength,
    this.enabled = true,
    this.readOnly = false,
    this.invalid = false,
    this.pill = false,
    this.clearOnEscape = true,
    this.autofocus = false,
    this.monospace = false,
    this.style,
    this.size = AetherControlSize.standard,
    this.onChanged,
    this.onSubmitted,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.scrollPadding = const EdgeInsets.all(20.0),
    this.inputFormatters,
    this.prefixWidget,
    this.suffixWidget,
    this.tabularFigures = false,
    this.minLines = 1,
    this.maxLines = 1,
    this.valueOffset,
    this._valueScale,
    this._expandOnReadOnlyFocus = false,
    this._centerText = false,
    this._inputOverlay,
  }) : assert(controller == null || initialValue == null),
       assert(maxLength == null || maxLength > 0);
  final Widget? prefixWidget, suffixWidget, _inputOverlay;
  final bool tabularFigures,
      autofocus,
      monospace,
      _expandOnReadOnlyFocus,
      _centerText;
  final TextStyle? style;
  final int minLines, maxLines;
  final AetherSpringController? valueOffset, _valueScale;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? initialValue,
      label,
      helperText,
      errorText,
      hintText,
      semanticLabel,
      prefix,
      suffix;
  final AetherIconName? leadingIcon, trailingIcon;
  final bool clearable,
      password,
      showCounter,
      enabled,
      readOnly,
      invalid,
      pill,
      clearOnEscape;
  final int? maxLength;
  final AetherControlSize size;
  final ValueChanged<String>? onChanged, onSubmitted;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final EdgeInsets scrollPadding;
  final List<TextInputFormatter>? inputFormatters;
  @override
  State<AetherTextField> createState() => _FieldState();
}

class _FieldState extends State<AetherTextField>
    with SingleTickerProviderStateMixin, _Springs<AetherTextField> {
  late final owned = TextEditingController(text: widget.initialValue);
  final localFocus = FocusNode();
  TextEditingController get editor => widget.controller ?? owned;
  FocusNode get node => widget.focusNode ?? localFocus;
  late final expand = spring();
  late final grow = spring()
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 620,
        dampingRatio: 0.80,
      ),
    );
  late final clearSpring = spring()
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 900,
        dampingRatio: 0.56,
      ),
    );
  AetherTimedColor? _bgColor, _borderColor, _leadingColor;
  bool _clearInit = false;
  late final shakeTime = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final shake = TweenSequence<double>([
    for (final (from, to, duration, curve) in [
      (0.0, -7.0, 48, Curves.easeOutQuad),
      (-7.0, 6.0, 56, Curves.easeInOutQuad),
      (6.0, -4.0, 52, Curves.easeInOutQuad),
      (-4.0, 2.0, 48, Curves.easeInOutQuad),
      (2.0, 0.0, 46, Curves.easeOutQuad),
    ])
      TweenSequenceItem(
        tween: Tween(begin: from, end: to).chain(CurveTween(curve: curve)),
        weight: duration.toDouble(),
      ),
  ]).animate(shakeTime);
  bool reveal = false;
  void _shake() {
    if (!reduced) shakeTime.forward(from: 0);
  }

  void _watch(TextEditingController? controller, bool attach) {
    if (controller is AetherTextFieldController) {
      if (attach) {
        controller._shake.addListener(_shake);
      } else {
        controller._shake.removeListener(_shake);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _watch(widget.controller, true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduced) shakeTime.reset();
    _bgColor?.reduceMotion = reduced;
    _borderColor?.reduceMotion = reduced;
    _leadingColor?.reduceMotion = reduced;
  }

  @override
  void didUpdateWidget(AetherTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.password != widget.password) reveal = false;
    if (oldWidget.controller != widget.controller) {
      _watch(oldWidget.controller, false);
      _watch(widget.controller, true);
      if (widget.controller == null) owned.value = oldWidget.controller!.value;
    }
  }

  @override
  void dispose() {
    _watch(widget.controller, false);
    _bgColor?.dispose();
    _borderColor?.dispose();
    _leadingColor?.dispose();
    owned.dispose();
    localFocus.dispose();
    shakeTime.dispose();
    super.dispose();
  }

  void _clear() {
    editor.clear();
    widget.onChanged?.call('');
    node.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget,
        c = AetherTheme.colorsOf(context),
        m = AetherTheme.metricsOf(context);
    final h = w.size.height(m),
        glyph = w.size == AetherControlSize.small ? 16.0 : m.iconSizeButton;
    final line = AetherTheme.layoutOf(context).hairline;
    final dark = c.scheme.brightness == Brightness.dark;
    final isInvalid = w.invalid || w.errorText != null;
    final accent = isInvalid ? c.danger : c.primary;
    final lab = AetherSurfaceLab.maybeOf(context);
    final bg = !w.enabled || w.readOnly
        ? c.surfaceContainer
        : dark
        ? c.surfaceContainerLow
        : c.surfaceContainerLowest;
    final typography = AetherTheme.typographyOf(context);
    final mono = w.monospace ? typography.monoBody : null;
    final style = typography
        .style(w.size.body)
        .copyWith(
          fontFamily: mono?.fontFamily,
          fontFamilyFallback: mono?.fontFamilyFallback,
          fontFeatures: w.tabularFigures
              ? const [FontFeature.tabularFigures()]
              : null,
          color: w.enabled ? c.onSurface : c.onSurfaceVariant,
        )
        .merge(w.style);
    Widget action(AetherIconName icon, String label, VoidCallback callback) =>
        AetherIconButton(
          icon: icon,
          semanticLabel: label,
          onPressed: w.enabled ? callback : null,
          size: AetherControlSize.small,
        );
    Widget adorn(String text) => AetherText(
      text,
      role: AetherTypeRole.bodySmall,
      color: c.onSurfaceVariant,
    );
    final field = Focus(
      canRequestFocus: false,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape) {
          return KeyEventResult.ignored;
        }
        if (w.clearable &&
            w.clearOnEscape &&
            !w.readOnly &&
            editor.text.isNotEmpty) {
          _clear();
        } else {
          node.unfocus();
        }
        return KeyEventResult.handled;
      },
      child: MotionTransform(
        motion: shake,
        matrix: (s) => centeredMatrix(s, 1, Offset(shake.value, 0)),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fieldWidth = constraints.maxWidth;
            return ListenableBuilder(
              listenable: Listenable.merge([
                editor,
                node,
                w.valueOffset,
                w._valueScale,
              ]),
              builder: (context, child) {
                final canExpand =
                    w.enabled && (!w.readOnly || w._expandOnReadOnlyFocus);
                final focused = node.hasFocus && canExpand;
                if (expand.target != (focused ? 1 : 0)) {
                  expand.drive(AetherMotionTokens.inputFocus, focused);
                  if (focused && !reduced && expand.velocity < 12) {
                    expand.kick(12 - expand.velocity);
                  }
                }
                final targetBorder = isInvalid
                    ? c.danger
                    : !w.enabled
                    ? c.outlineVariant
                    : focused
                    ? accent
                    : c.outline;
                final targetLeading = !w.enabled
                    ? c.outline
                    : isInvalid
                    ? c.danger
                    : focused
                    ? accent
                    : c.onSurfaceVariant;
                final bgColor = _bgColor ??= AetherTimedColor(bg);
                final borderColor = _borderColor ??= AetherTimedColor(
                  targetBorder,
                );
                final leadingColor = _leadingColor ??= AetherTimedColor(
                  targetLeading,
                );
                bgColor
                  ..reduceMotion = reduced
                  ..animateTo(
                    bg,
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                  );
                borderColor
                  ..reduceMotion = reduced
                  ..animateTo(
                    targetBorder,
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                  );
                leadingColor
                  ..reduceMotion = reduced
                  ..animateTo(
                    targetLeading,
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                  );
                final clear =
                    w.enabled &&
                    w.clearable &&
                    !w.readOnly &&
                    editor.text.isNotEmpty;
                if (!_clearInit) {
                  _clearInit = true;
                  clearSpring.snapTo(clear ? 1.0 : 0.0);
                } else if (clearSpring.target != (clear ? 1.0 : 0.0)) {
                  clearSpring.animateTo(clear ? 1.0 : 0.0);
                }
                final n = editor.text.characters.length;
                double height = h;
                if (w.maxLines > 1) {
                  final painter =
                      TextPainter(
                        text: TextSpan(text: editor.text, style: style),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                      )..layout(
                        maxWidth: math.max(
                          1,
                          fieldWidth -
                              2 * m.formPaddingH -
                              (w.showCounter ? 68 : 0),
                        ),
                      );
                  final lines = painter.computeLineMetrics().length.clamp(
                    w.minLines,
                    w.maxLines,
                  );
                  height = 16 + lines * painter.preferredLineHeight;
                  painter.dispose();
                  if (grow.target == 0) {
                    grow.snapTo(height);
                  } else {
                    grow.animateTo(height);
                  }
                }
                return ListenableBuilder(
                  listenable: grow,
                  builder: (_, _) => AetherFocusRing(
                    focused: focused,
                    invalid: isInvalid,
                    borderRadius: BorderRadius.circular(
                      w.pill ? height / 2 : 8,
                    ),
                    child: CustomPaint(
                      painter: _Paint(
                        [expand, bgColor, borderColor, ?lab?.pageLight?.scroll],
                        (canvas, size) {
                          final spread = math.max(0.0, expand.value);
                          final rect = (Offset.zero & size).inflate(
                            2 * expand.value,
                          );
                          final box = RRect.fromRectAndRadius(
                            rect,
                            Radius.circular(
                              w.pill ? rect.height / 2 : 8 + spread,
                            ),
                          );
                          if (spread > 0) {
                            _stroke(
                              canvas,
                              box.inflate(3 * spread),
                              accent.withValues(
                                alpha: (dark ? .26 : .18) * math.min(1, spread),
                              ),
                              4,
                            );
                          }
                          canvas.drawRRect(box, Paint()..color = bgColor.value);
                          lab?.rim(
                            canvas,
                            Path()..addRRect(box.deflate(line)),
                            anchor: context,
                            inset: true,
                            travel: spread,
                          );
                          _stroke(canvas, box, borderColor.value, line);
                        },
                      ),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: w.enabled ? node.requestFocus : null,
                        child: Container(
                          height: w.maxLines > 1 ? grow.value : height,
                          padding: EdgeInsets.symmetric(
                            horizontal: m.formPaddingH,
                          ),
                          child: Row(
                            spacing: 6,
                            children: [
                              if (w.leadingIcon != null)
                                ListenableBuilder(
                                  listenable: leadingColor,
                                  builder: (_, _) => AetherIcon(
                                    w.leadingIcon,
                                    size: glyph,
                                    color: leadingColor.value,
                                  ),
                                ),
                              ?w.prefixWidget,
                              if (w.prefix != null) adorn(w.prefix!),
                              Expanded(
                                child: Stack(
                                  alignment: w._centerText
                                      ? Alignment.center
                                      : AlignmentDirectional.centerStart,
                                  children: [
                                    if (editor.text.isEmpty &&
                                        w.hintText != null)
                                      IgnorePointer(
                                        child: Text(
                                          w.hintText!,
                                          style: style.copyWith(
                                            color: c.outline,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    Semantics(
                                      label:
                                          w.semanticLabel ??
                                          w.label ??
                                          w.hintText,
                                      child: Transform.translate(
                                        offset: Offset(
                                          0,
                                          w.valueOffset?.value ?? 0,
                                        ),
                                        child: Transform.scale(
                                          scale:
                                              1.0 +
                                              0.04 *
                                                  (w._valueScale?.value ?? 0),
                                          child: TextField(
                                            autofocus: w.autofocus,
                                            minLines: w.minLines,
                                            maxLines: w.maxLines,
                                            textAlign: w._centerText
                                                ? TextAlign.center
                                                : TextAlign.start,
                                            controller: editor,
                                            focusNode: node,
                                            enabled: w.enabled,
                                            readOnly: w.readOnly,
                                            keyboardType: w.keyboardType,
                                            textInputAction: w.textInputAction,
                                            textCapitalization:
                                                w.textCapitalization,
                                            autofillHints: w.autofillHints,
                                            scrollPadding: w.scrollPadding,
                                            decoration: null,
                                            style: style,
                                            cursorColor: accent,
                                            obscureText: w.password && !reveal,
                                            enableSuggestions: !w.password,
                                            autocorrect: !w.password,
                                            inputFormatters: [
                                              ...?w.inputFormatters,
                                              if (w.maxLength != null)
                                                LengthLimitingTextInputFormatter(
                                                  w.maxLength,
                                                ),
                                            ],
                                            onChanged: w.onChanged,
                                            onSubmitted: w.onSubmitted,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (w._inputOverlay != null)
                                      Positioned.fill(child: w._inputOverlay),
                                  ],
                                ),
                              ),
                              if (w.clearable)
                                ListenableBuilder(
                                  listenable: clearSpring,
                                  builder: (_, child) {
                                    final v = clearSpring.value;
                                    if (!clear && v <= 0.02) {
                                      return const SizedBox.shrink();
                                    }
                                    return IgnorePointer(
                                      ignoring: !clear,
                                      child: Align(
                                        widthFactor: v.clamp(0.0, 1.0),
                                        alignment: Alignment.center,
                                        child: Opacity(
                                          opacity: v.clamp(0.0, 1.0),
                                          child: Transform.scale(
                                            scale: 0.55 + 0.45 * v,
                                            child: child,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                  child: action(
                                    AetherIcons.close,
                                    'Clear',
                                    _clear,
                                  ),
                                ),
                              if (w.password)
                                action(
                                  reveal
                                      ? AetherIcons.visibilityOff
                                      : AetherIcons.visibility,
                                  reveal ? 'Hide password' : 'Show password',
                                  () {
                                    setState(() => reveal = !reveal);
                                    node.requestFocus();
                                  },
                                ),
                              if (w.showCounter)
                                AetherText(
                                  w.maxLength == null
                                      ? '$n'
                                      : '$n/${w.maxLength}',
                                  role: AetherTypeRole.labelSmall,
                                  color: isInvalid || n == w.maxLength
                                      ? c.danger
                                      : c.onSurfaceVariant,
                                  tabularFigures: true,
                                ),
                              if (w.suffix != null) adorn(w.suffix!),
                              ?w.suffixWidget,
                              if (w.trailingIcon != null)
                                AetherIcon(
                                  w.trailingIcon,
                                  size: glyph,
                                  color: isInvalid
                                      ? c.danger
                                      : w.enabled
                                      ? c.onSurfaceVariant
                                      : c.outline,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
    final statusText = w.errorText ?? w.helperText;
    if (w.label == null && statusText == null) return field;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        if (w.label != null)
          AetherText(
            w.label!,
            role: AetherTypeRole.labelMedium,
            emphasized: true,
            color: w.enabled ? c.onSurface : c.onSurfaceVariant,
          ),
        field,
        if (statusText != null)
          Semantics(
            liveRegion: w.errorText != null,
            child: AetherText(
              statusText,
              role: AetherTypeRole.bodySmall,
              color: w.errorText != null ? c.danger : c.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
