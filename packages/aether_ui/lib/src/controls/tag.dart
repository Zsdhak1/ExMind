part of 'controls.dart';

/// Supply [onChanged] for a controlled filter and [onClose] for removal.
class AetherTag extends StatefulWidget {
  const AetherTag({
    super.key,
    required this.label,
    this.checked = false,
    this.onChanged,
    this.onClose,
    this.onPressed,
    this.enabled = true,
    this.dot = false,
    this.leadingIcon,
    this.pill = false,
    this.outlined = false,
    this.showCheckmark = true,
    this.tone = AetherTone.neutral,
    this.size = AetherControlSize.standard,
    this.focusNode,
  });
  final String label;
  final bool checked, enabled, dot, pill, outlined, showCheckmark;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onClose, onPressed;
  final AetherIconName? leadingIcon;
  final AetherTone tone;
  final AetherControlSize size;
  final FocusNode? focusNode;
  @override
  State<AetherTag> createState() => _TagState();
}

class _TagState extends State<AetherTag> with _Springs<AetherTag> {
  late final press = spring(), check = spring(widget.checked ? 1 : 0);
  final _bgColor = AetherTimedColor(Colors.transparent);
  final _borderColor = AetherTimedColor(Colors.transparent);
  bool _colorsPrimed = false;
  bool _closeHover = false;
  bool _closePressed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bgColor.reduceMotion = reduced;
    _borderColor.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _bgColor.dispose();
    _borderColor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget, c = AetherTheme.colorsOf(context), i = w.size.index;
    final filter = w.onChanged != null || w.checked;
    final ink =
        (w.checked && w.tone == AetherTone.neutral
                ? AetherTone.primary
                : w.tone)
            .resolve(c);
    final plain = w.outlined || filter && !w.checked;
    final high = AetherTheme.of(context).contrastLevel >= .8;
    final hasBorder = plain || (high && filter);
    final bg = !w.enabled
        ? c.surfaceContainer
        : plain
        ? Colors.transparent
        : ink.container;
    final borderColor = !hasBorder
        ? Colors.transparent
        : !w.enabled
        ? c.outlineVariant
        : w.checked
        ? ink.base
        : c.outlineVariant;
    final fg = !w.enabled
        ? c.outline
        : plain
        ? c.onSurfaceVariant
        : ink.onContainer;
    if (!_colorsPrimed) {
      _colorsPrimed = true;
      _bgColor.snapTo(bg);
      _borderColor.snapTo(borderColor);
    } else {
      _bgColor.animateTo(bg, duration: const Duration(milliseconds: 140));
      _borderColor.animateTo(
        borderColor,
        duration: const Duration(milliseconds: 140),
      );
    }
    final h = math.max(
      [20.0, 24.0, 30.0][i],
      AetherTheme.metricsOf(context).smallControlHeight + [-8, -4, 2][i],
    );
    final pad = [7.0, 9.0, 12.0][i], glyph = 11.0 + i * 2;
    final r = BorderRadius.circular(w.pill ? h / 2 : 6);
    final close = w.enabled ? w.onClose : null;
    final showAutoCheck =
        filter && w.showCheckmark && w.leadingIcon == null && !w.dot;
    final activate = !w.enabled
        ? null
        : w.onChanged == null
        ? w.onPressed
        : () {
            w.onChanged!(!w.checked);
            w.onPressed?.call();
          };
    check.drive(AetherMotionTokens.tagCheck, showAutoCheck && w.checked);
    final hairline = AetherTheme.layoutOf(context).hairline;
    final rowGap = i == 0 ? 4.0 : 5.0;
    return _Action(
      focusNode: w.focusNode,
      excludeFromSemantics: true,
      activate: activate,
      onDelete: close,
      haptic: AetherHapticStyle.selection,
      builder: (hover, down, focus) {
        final bodyHover = hover && !_closeHover;
        final bodyPressed = down && !_closePressed;
        press.drive(AetherMotionTokens.tagPress, bodyPressed);
        final lab = w.enabled && !plain
            ? AetherSurfaceLab.maybeOf(context)
            : null;
        final stateContent = AetherStateLayer(
          hovered: bodyHover,
          pressed: bodyPressed,
          selected: w.enabled && w.onChanged != null && w.checked,
          color: fg,
          borderRadius: r,
          child: Container(
            height: h,
            padding: EdgeInsets.only(
              left: pad,
              right: w.onClose == null ? pad : 3,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (w.dot) ...[
                  Container(
                    width: 5.0 + i,
                    height: 5.0 + i,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: w.enabled ? ink.base : fg,
                    ),
                  ),
                  SizedBox(width: rowGap),
                ] else if (w.leadingIcon != null) ...[
                  AetherIcon(
                    w.leadingIcon,
                    size: glyph,
                    color: fg,
                    filled: true,
                  ),
                  SizedBox(width: rowGap),
                ] else if (showAutoCheck)
                  ListenableBuilder(
                    listenable: check,
                    builder: (_, _) {
                      final prog = check.value.clamp(0.0, 1.0);
                      if (prog <= .01) return const SizedBox.shrink();
                      return Padding(
                        padding: EdgeInsets.only(right: rowGap * prog),
                        child: ClipRect(
                          child: SizedBox(
                            width: (glyph * prog).roundToDouble(),
                            height: glyph,
                            child: OverflowBox(
                              maxWidth: glyph,
                              maxHeight: glyph,
                              child: Opacity(
                                opacity: prog,
                                child: Transform.scale(
                                  scale: .45 + .55 * prog,
                                  child: AetherIcon(
                                    AetherIcons.check,
                                    size: glyph,
                                    color: fg,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                Flexible(
                  child: Semantics(
                    container: true,
                    checked: filter ? w.checked : null,
                    button: !filter && w.onPressed != null,
                    enabled: w.enabled,
                    onTap: activate == null
                        ? null
                        : () {
                            _feedback();
                            activate();
                          },
                    child: AetherText(
                      w.label,
                      role: [
                        AetherTypeRole.labelSmall,
                        AetherTypeRole.labelMedium,
                        AetherTypeRole.labelLarge,
                      ][i],
                      color: fg,
                      maxLines: 1,
                    ),
                  ),
                ),
                if (w.onClose != null) ...[
                  SizedBox(width: rowGap),
                  Semantics(
                    container: true,
                    button: true,
                    label: 'Remove ${w.label}',
                    enabled: w.enabled,
                    child: MouseRegion(
                      onEnter: (_) {
                        if (!_closeHover) setState(() => _closeHover = true);
                      },
                      onExit: (_) {
                        if (_closeHover) setState(() => _closeHover = false);
                      },
                      child: Listener(
                        onPointerDown: close == null
                            ? null
                            : (e) {
                                if (e.buttons == kPrimaryButton &&
                                    !_closePressed) {
                                  setState(() => _closePressed = true);
                                }
                              },
                        onPointerUp: (_) {
                          if (_closePressed) {
                            setState(() => _closePressed = false);
                          }
                        },
                        onPointerCancel: (_) {
                          if (_closePressed) {
                            setState(() => _closePressed = false);
                          }
                        },
                        child: _Action(
                          activate: close,
                          onDelete: close,
                          haptic: AetherHapticStyle.selection,
                          builder: (over, pressed, focused) => AetherFocusRing(
                            focused: focused,
                            invalid: w.tone == AetherTone.danger,
                            borderRadius: BorderRadius.circular(h),
                            child: AetherStateLayer(
                              hovered: over,
                              pressed: pressed,
                              color: fg,
                              borderRadius: BorderRadius.circular(h),
                              child: SizedBox.square(
                                dimension: h - 4,
                                child: Center(
                                  child: Transform.scale(
                                    scale: pressed ? .86 : 1.0,
                                    child: AetherIcon(
                                      AetherIcons.close,
                                      size: glyph,
                                      color: fg,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
        return MotionTransform(
          motion: press,
          matrix: (s) => centeredMatrix(s, 1 - .045 * press.value),
          child: AetherFocusRing(
            focused: focus,
            invalid: w.tone == AetherTone.danger,
            borderRadius: r,
            child: ListenableBuilder(
              listenable: Listenable.merge([_bgColor, _borderColor]),
              builder: (_, child) => AetherSurfaceBox(
                lab: lab,
                borderRadius: r,
                fill: _bgColor.value,
                borderColor: hasBorder ? _borderColor.value : null,
                borderWidth: hasBorder ? hairline : 0,
                height: .55,
                travel: -press.value,
                child: child,
              ),
              child: stateContent,
            ),
          ),
        );
      },
    );
  }
}
