import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../core/motion_effects.dart';
import '../interaction/cell_hover.dart';

enum AetherDateTimeMode { date, time, dateTime }

String _two(int n) => n.toString().padLeft(2, '0');

AetherSpringSpec _dtSpec(double k, double z) =>
    AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: k,
      dampingRatio: z,
    );

class AetherDateTimePicker extends StatefulWidget {
  const AetherDateTimePicker({
    super.key,
    this.value,
    required this.onChanged,
    this.onClear,
    this.clearable = false,
    this.clearLabel = 'Clear',
    this.placeholder,
    this.initialDate,
    this.size = AetherControlSize.standard,
    this.mode = AetherDateTimeMode.dateTime,
    this.use24Hour = true,
    this.showSeconds = false,
    this.minuteStep = 1,
    this.firstDayOfWeek = 1,
    this.minYear = 1970,
    this.maxYear = 2099,
    this.invalid = false,
    this.pill = false,
    this.enabled = true,
  }) : assert(minYear <= maxYear),
       assert(firstDayOfWeek >= 1 && firstDayOfWeek <= 7),
       assert(minuteStep > 0 && minuteStep <= 60);
  final DateTime? value, initialDate;
  final ValueChanged<DateTime> onChanged;
  final VoidCallback? onClear;
  final bool clearable, invalid, pill, enabled;
  final String clearLabel;
  final String? placeholder;
  final AetherControlSize size;
  final AetherDateTimeMode mode;
  final bool use24Hour, showSeconds;

  /// Weekdays follow DateTime.monday through DateTime.sunday.
  final int firstDayOfWeek;
  final int minuteStep, minYear, maxYear;
  DateTime? get normalized => value == null ? null : _change(value!);
  DateTime get _seed => normalized ?? _change(initialDate ?? DateTime.now());
  DateTime _change(
    DateTime d, {
    int? year,
    int? month,
    int? day,
    int? hour,
    int? minute,
    int? second,
  }) {
    final y = (year ?? d.year).clamp(minYear, maxYear), m = month ?? d.month;
    return d.copyWith(
      year: y,
      month: m,
      day: math.min(day ?? d.day, DateTime.utc(y, m + 1, 0).day),
      hour: hour,
      minute: (minute ?? d.minute) ~/ minuteStep * minuteStep,
      second: second,
    );
  }

  @override
  State<AetherDateTimePicker> createState() => AetherDateTimePickerState();
}

/// Imperatively presents an Aether date/time picker dialog and resolves to
/// the confirmed [DateTime], or `null` if cancelled/dismissed.
Future<DateTime?> showAetherDatePicker({
  required BuildContext context,
  DateTime? initialValue,
  AetherDateTimeMode mode = AetherDateTimeMode.date,
  String? title,
  String confirmText = 'OK',
  String cancelText = 'Cancel',
  bool use24Hour = true,
  bool showSeconds = false,
  int minuteStep = 1,
  int firstDayOfWeek = 1,
  int minYear = 1970,
  int maxYear = 2099,
  bool adaptToBottomSheet = true,
  String dateTabLabel = 'Date',
  String timeTabLabel = 'Time',
  bool useRootNavigator = true,
}) {
  final seed = initialValue ?? DateTime.now();
  var draft = seed;
  final isCompact = MediaQuery.sizeOf(context).width < 600;
  final compactTabs = mode == AetherDateTimeMode.dateTime && isCompact;
  final width = mode == AetherDateTimeMode.dateTime && !compactTabs
      ? 548.0
      : compactTabs
      ? 340.0
      : 320.0;
  return showAetherDialog<DateTime>(
    context: context,
    width: width,
    adaptToBottomSheet: adaptToBottomSheet,
    header: title == null ? null : Text(title),
    useRootNavigator: useRootNavigator,
    builder: (ctx) {
      final options = AetherDateTimePicker(
        value: draft,
        mode: mode,
        use24Hour: use24Hour,
        showSeconds: showSeconds,
        minuteStep: minuteStep,
        firstDayOfWeek: firstDayOfWeek,
        minYear: minYear,
        maxYear: maxYear,
        onChanged: (v) => draft = v,
      );
      draft = options._seed;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Center(
            child: _Body(
              options,
              compactTabs: compactTabs,
              dateTabLabel: dateTabLabel,
              timeTabLabel: timeTabLabel,
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              AetherButton(
                label: cancelText,
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
              AetherButton(
                label: confirmText,
                onPressed: () => Navigator.of(ctx).pop(draft),
              ),
            ],
          ),
        ],
      );
    },
  );
}

class AetherDateTimePickerState extends State<AetherDateTimePicker> {
  final handle = AetherOverlayController();
  final _focus = FocusNode();
  final _shake = AetherShakeController(style: AetherShakeStyle.standard);
  late final _focusExpand = AetherSpringController(spec: _dtSpec(560, 0.52));
  late final _chevron = AetherSpringController(spec: _dtSpec(560, 0.56));
  late final _clearSpring = AetherSpringController(spec: _dtSpec(900, 0.56));
  final _stateOpacity = AetherTimedScalar(0.0);
  final _clearStateOpacity = AetherTimedScalar(0.0);
  AetherTimedColor? _bgColor, _borderColor, _iconColor;
  bool _focused = false,
      _opened = false,
      _hovered = false,
      _pressed = false,
      _clearHovered = false,
      _clearPressed = false,
      _wasActive = false,
      _primed = false;

  /// Triggers the 250 ms 5-segment horizontal validation shake matching Qt's
  /// `DateTimePicker.shake()`.
  void shake() => _shake.trigger();

  void _syncActive() {
    final active = widget.enabled && (_focused || _opened);
    _focusExpand.updateSpec(active ? _dtSpec(520, 0.42) : _dtSpec(560, 0.52));
    if (active && !_wasActive && !_focusExpand.reduceMotion) {
      _focusExpand.kick(math.max(0.0, 12.0 - _focusExpand.velocity));
    }
    _wasActive = active;
    _focusExpand.animateTo(active ? 1.0 : 0.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _shake.reduceMotion = reduce;
    _focusExpand.reduceMotion = reduce;
    _chevron.reduceMotion = reduce;
    _clearSpring.reduceMotion = reduce;
    _stateOpacity.reduceMotion = reduce;
    _clearStateOpacity.reduceMotion = reduce;
    _bgColor?.reduceMotion = reduce;
    _borderColor?.reduceMotion = reduce;
    _iconColor?.reduceMotion = reduce;
  }

  @override
  void didUpdateWidget(AetherDateTimePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _syncActive();
  }

  @override
  void dispose() {
    _focus.dispose();
    _shake.dispose();
    _focusExpand.dispose();
    _chevron.dispose();
    _clearSpring.dispose();
    _stateOpacity.dispose();
    _clearStateOpacity.dispose();
    _bgColor?.dispose();
    _borderColor?.dispose();
    _iconColor?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final colors = theme.colors;
    final shapes = theme.shapes;
    final metrics = theme.metrics;
    final dark = theme.brightness == Brightness.dark;
    final hairline = AetherTheme.layoutOf(context).hairline;
    final d = widget.normalized,
        clock = widget.mode != AetherDateTimeMode.date,
        date = widget.mode != AetherDateTimeMode.time;
    final String label;
    if (d == null) {
      label =
          widget.placeholder ??
          switch (widget.mode) {
            AetherDateTimeMode.date => 'Select date',
            AetherDateTimeMode.time => 'Select time',
            AetherDateTimeMode.dateTime => 'Select date & time',
          };
    } else {
      final h = widget.use24Hour
          ? d.hour
          : d.hour % 12 == 0
          ? 12
          : d.hour % 12;
      final seconds = widget.showSeconds ? ':${_two(d.second)}' : '';
      final period = widget.use24Hour ? '' : (d.hour < 12 ? ' AM' : ' PM');
      label = [
        if (date) '${d.year}-${_two(d.month)}-${_two(d.day)}',
        if (clock) '${_two(h)}:${_two(d.minute)}$seconds$period',
      ].join('  ');
    }
    final showClear =
        widget.enabled &&
        (widget.clearable || widget.onClear != null) &&
        d != null &&
        widget.onClear != null;
    _clearSpring.animateTo(showClear ? 1.0 : 0.0);
    if (!_primed) _clearSpring.snapTo(showClear ? 1.0 : 0.0);

    final active = widget.enabled && (_focused || _opened);
    final bgTarget = !widget.enabled
        ? colors.surfaceContainer
        : dark
        ? colors.surfaceContainerLow
        : colors.surfaceContainerLowest;
    final borderTarget = widget.invalid
        ? colors.danger
        : !widget.enabled
        ? colors.outlineVariant
        : active
        ? colors.primary
        : _hovered
        ? colors.outline
        : colors.outline;
    final iconTarget = !widget.enabled
        ? colors.outline
        : widget.invalid
        ? colors.danger
        : active
        ? colors.primary
        : colors.onSurfaceVariant;
    _bgColor ??= AetherTimedColor(bgTarget);
    _borderColor ??= AetherTimedColor(borderTarget);
    _iconColor ??= AetherTimedColor(iconTarget);
    _bgColor!.animateTo(
      bgTarget,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    _borderColor!.animateTo(
      borderTarget,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    _iconColor!.animateTo(
      iconTarget,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );

    final stateTarget = !widget.enabled
        ? 0.0
        : _pressed
        ? 0.12
        : (_hovered && !_opened)
        ? 0.08
        : 0.0;
    final clearStateTarget = _clearPressed
        ? 0.12
        : _clearHovered
        ? 0.08
        : 0.0;
    if (!_primed) {
      _primed = true;
      _stateOpacity.snapTo(stateTarget);
      _clearStateOpacity.snapTo(clearStateTarget);
    } else {
      _stateOpacity.animateTo(
        stateTarget,
        duration: Duration(milliseconds: _pressed ? 60 : 120),
        curve: Curves.easeOutCubic,
      );
      _clearStateOpacity.animateTo(
        clearStateTarget,
        duration: Duration(milliseconds: _clearPressed ? 60 : 120),
        curve: Curves.easeOutCubic,
      );
    }

    final h = widget.size.height(metrics);
    final padH = widget.size == AetherControlSize.small ? 10.0 : 12.0;
    final iconSize = widget.size == AetherControlSize.small ? 14.0 : 16.0;
    final clearBtnSize = widget.size == AetherControlSize.small ? 18.0 : 20.0;
    final haloColor = (widget.invalid ? colors.danger : colors.primary)
        .withValues(alpha: dark ? 0.26 : 0.18);

    final stacked = date && clock && MediaQuery.sizeOf(context).width < 540;
    final popW = date && clock && !stacked ? 500.0 : 274.0;
    final popMaxH = (stacked ? 612.0 : 380.0);

    return AetherOverlayAnchor(
      controller: handle,
      enabled: widget.enabled,
      layer: AetherOverlayLayer.popover,
      kind: AetherPopupKind.popover,
      closeTimeout: const Duration(milliseconds: 185),
      onChanged: (v) {
        setState(() => _opened = v);
        _chevron.animateTo(v ? 180.0 : 0.0);
        _syncActive();
      },
      builder: (context, anchor, viewport, c) {
        final safe = MediaQuery.paddingOf(context);
        final margin = 8.0;
        final left = safe.left + margin,
            right = viewport.width - safe.right - margin,
            top = safe.top + margin,
            bottom =
                viewport.height -
                MediaQuery.viewInsetsOf(context).bottom -
                safe.bottom -
                margin;
        final width = math.min(popW, math.max(0.0, right - left));
        final spaceBelow = bottom - (anchor.bottom + 6);
        final spaceAbove = anchor.top - 6 - top;
        final openAbove =
            spaceBelow < math.min(popMaxH, 300) && spaceAbove > spaceBelow;
        final alignRight =
            (right - anchor.left) < width && (anchor.right - left) >= width;
        final x = (alignRight ? anchor.right - width : anchor.left)
            .clamp(left, math.max(left, right - width))
            .toDouble();
        final availH = math.max(
          0.0,
          math.min(popMaxH, openAbove ? spaceAbove : spaceBelow),
        );
        final startSize = Size(
          math.max(48.0, math.min(width * 0.72, anchor.width)),
          math.max(24.0, math.min(availH * 0.20, anchor.height)),
        );
        final origin = Alignment(alignRight ? 1 : -1, openAbove ? 1 : -1);
        final formattedPreview = d == null ? label : label;
        return Stack(
          children: [
            Positioned(
              left: x,
              width: width,
              top: openAbove ? null : anchor.bottom + 6,
              bottom: openAbove ? viewport.height - (anchor.top - 6) : null,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: availH),
                child: AetherMorphingPopup(
                  controller: c,
                  origin: origin,
                  triggerHeight: anchor.height,
                  startSize: startSize,
                  startRadius: shapes.sm,
                  showArrow: false,
                  elevation: 3,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(10),
                    child: _Body(
                      widget,
                      controller: c,
                      formattedText: formattedPreview,
                      showClearInFooter:
                          widget.mode == AetherDateTimeMode.date && showClear,
                      onClose: c.close,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      childBuilder: (context, open) => ListenableBuilder(
        listenable: _shake,
        builder: (_, child) =>
            Transform.translate(offset: Offset(_shake.value, 0), child: child),
        child: Semantics(
          button: true,
          enabled: widget.enabled,
          label: label,
          child: Focus(
            focusNode: _focus,
            canRequestFocus: widget.enabled,
            onFocusChange: (v) {
              setState(() => _focused = v);
              _syncActive();
            },
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final k = event.logicalKey;
              if (widget.enabled &&
                  (k == LogicalKeyboardKey.space ||
                      k == LogicalKeyboardKey.enter ||
                      k == LogicalKeyboardKey.numpadEnter ||
                      k == LogicalKeyboardKey.arrowDown)) {
                open.open();
                return KeyEventResult.handled;
              }
              if (k == LogicalKeyboardKey.escape) {
                if (_opened) {
                  open.close();
                  return KeyEventResult.handled;
                } else if (showClear) {
                  widget.onClear?.call();
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: MouseRegion(
              cursor: widget.enabled
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() {
                _hovered = false;
                _pressed = false;
              }),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTapDown: widget.enabled
                    ? (_) => setState(() => _pressed = true)
                    : null,
                onTapUp: widget.enabled
                    ? (_) => setState(() => _pressed = false)
                    : null,
                onTapCancel: widget.enabled
                    ? () => setState(() => _pressed = false)
                    : null,
                onTap: widget.enabled
                    ? () {
                        _focus.requestFocus();
                        open.toggle();
                      }
                    : null,
                child: AetherFocusRing(
                  focused: _focused,
                  borderRadius: BorderRadius.circular(
                    widget.pill ? h * 0.5 : shapes.sm,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: h,
                      minWidth: widget.mode == AetherDateTimeMode.dateTime
                          ? 224
                          : 172,
                    ),
                    child: IntrinsicWidth(
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.centerLeft,
                        children: [
                          Positioned.fill(
                            child: ListenableBuilder(
                              listenable: Listenable.merge([
                                _focusExpand,
                                _bgColor!,
                                _borderColor!,
                                _stateOpacity,
                              ]),
                              builder: (_, _) {
                                final exp = _focusExpand.value * 2.0;
                                final r = widget.pill
                                    ? (h + exp * 2.0) * 0.5
                                    : shapes.sm + math.max(0.0, exp) * 0.5;
                                return CustomPaint(
                                  painter: _DtTriggerBgPainter(
                                    expand: exp,
                                    spread: math.max(0.0, _focusExpand.value),
                                    radius: r,
                                    bgColor: _bgColor!.value,
                                    borderColor: _borderColor!.value,
                                    borderWidth: hairline,
                                    haloColor: haloColor,
                                    stateOpacity: _stateOpacity.value,
                                    stateColor: colors.onSurface,
                                  ),
                                );
                              },
                            ),
                          ),
                          SizedBox(
                            height: h,
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: padH),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  ListenableBuilder(
                                    listenable: _iconColor!,
                                    builder: (_, _) => AetherIcon(
                                      date
                                          ? AetherIcons.calendarToday
                                          : AetherIcons.timer,
                                      size: iconSize,
                                      color: _iconColor!.value,
                                    ),
                                  ),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.typography
                                          .style(widget.size.body)
                                          .copyWith(
                                            color: !widget.enabled
                                                ? colors.outline
                                                : d != null
                                                ? colors.onSurface
                                                : colors.onSurfaceVariant,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ),
                                  ListenableBuilder(
                                    listenable: Listenable.merge([
                                      _clearSpring,
                                      _clearStateOpacity,
                                    ]),
                                    builder: (_, _) {
                                      final cv = _clearSpring.value;
                                      if (!showClear && cv <= 0.02) {
                                        return const SizedBox.shrink();
                                      }
                                      return AetherInteractive(
                                        onActivate: () {
                                          handle.close();
                                          widget.onClear?.call();
                                        },
                                        semanticButton: true,
                                        semanticLabel: widget.clearLabel,
                                        focusRingBorderRadius:
                                            BorderRadius.circular(
                                              clearBtnSize * 0.5,
                                            ),
                                        builder: (hover, pressed, _) {
                                          _clearHovered = hover;
                                          _clearPressed = pressed;
                                          return Opacity(
                                            opacity: cv.clamp(0.0, 1.0),
                                            child: Transform.scale(
                                              scale: math.max(0.0, cv),
                                              child: SizedBox.square(
                                                dimension: clearBtnSize,
                                                child: CustomPaint(
                                                  painter:
                                                      _CircleStateLayerPainter(
                                                        opacity:
                                                            _clearStateOpacity
                                                                .value,
                                                        color: colors.onSurface,
                                                      ),
                                                  child: Center(
                                                    child: AetherIcon(
                                                      AetherIcons.close,
                                                      size: math.max(
                                                        12,
                                                        iconSize - 2,
                                                      ),
                                                      color: colors
                                                          .onSurfaceVariant,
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
                                  ListenableBuilder(
                                    listenable: _chevron,
                                    builder: (_, child) => Transform.rotate(
                                      angle: _chevron.value * math.pi / 180.0,
                                      child: child,
                                    ),
                                    child: AetherIcon(
                                      AetherIcons.expandMore,
                                      size: 18,
                                      color: widget.invalid
                                          ? colors.danger
                                          : widget.enabled
                                          ? colors.onSurfaceVariant
                                          : colors.outline,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DtTriggerBgPainter extends CustomPainter {
  const _DtTriggerBgPainter({
    required this.expand,
    required this.spread,
    required this.radius,
    required this.bgColor,
    required this.borderColor,
    required this.borderWidth,
    required this.haloColor,
    required this.stateOpacity,
    required this.stateColor,
  });
  final double expand, spread, radius, borderWidth, stateOpacity;
  final Color bgColor, borderColor, haloColor, stateColor;
  @override
  void paint(Canvas canvas, Size size) {
    final bgRect = Rect.fromLTWH(
      -expand,
      -expand,
      math.max(0.0, size.width + expand * 2.0),
      math.max(0.0, size.height + expand * 2.0),
    );
    final haloOp = math.min(1.0, spread);
    if (haloOp > 0.005) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          bgRect.inflate(3.0 * spread),
          Radius.circular(radius + 3.0 * spread),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = haloColor.withValues(alpha: haloColor.a * haloOp),
      );
    }
    final rr = RRect.fromRectAndRadius(bgRect, Radius.circular(radius));
    canvas.drawRRect(rr, Paint()..color = bgColor);
    if (stateOpacity > 0.0005 && stateColor.a > 0) {
      canvas.drawRRect(
        rr,
        Paint()
          ..color = stateColor.withValues(
            alpha: stateColor.a * stateOpacity.clamp(0.0, 0.16),
          ),
      );
    }
    if (borderWidth > 0) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..color = borderColor,
      );
    }
  }

  @override
  bool shouldRepaint(_DtTriggerBgPainter old) =>
      old.expand != expand ||
      old.spread != spread ||
      old.radius != radius ||
      old.bgColor != bgColor ||
      old.borderColor != borderColor ||
      old.borderWidth != borderWidth ||
      old.haloColor != haloColor ||
      old.stateOpacity != stateOpacity ||
      old.stateColor != stateColor;
}

class _CircleStateLayerPainter extends CustomPainter {
  const _CircleStateLayerPainter({required this.opacity, required this.color});
  final double opacity;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final a = opacity.clamp(0.0, 0.16);
    if (a <= 0.0005 || color.a <= 0) return;
    canvas.drawCircle(
      size.center(Offset.zero),
      math.min(size.width, size.height) * 0.5,
      Paint()..color = color.withValues(alpha: color.a * a),
    );
  }

  @override
  bool shouldRepaint(_CircleStateLayerPainter old) =>
      old.opacity != opacity || old.color != color;
}

class _Body extends StatefulWidget {
  const _Body(
    this.options, {
    this.controller,
    this.formattedText,
    this.showClearInFooter = false,
    this.compactTabs = false,
    this.dateTabLabel = 'Date',
    this.timeTabLabel = 'Time',
    this.onClose,
  });
  final AetherDateTimePicker options;
  final AetherOverlayController? controller;
  final String? formattedText;
  final bool showClearInFooter, compactTabs;
  final String dateTabLabel, timeTabLabel;
  final VoidCallback? onClose;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  AetherDateTimePicker get w => widget.options;
  late DateTime d = w._seed;
  bool months = false;
  int _compactTab = 0;
  late final _monthSlide = AetherSpringController(spec: _dtSpec(520, 0.72));
  late final _monthOpacity = AetherSpringController(
    value: 1,
    spec: _dtSpec(620, 0.90),
  );
  late final _yearSlide = AetherSpringController(spec: _dtSpec(520, 0.72));
  late final _yearOpacity = AetherSpringController(
    value: 1,
    spec: _dtSpec(620, 0.90),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    for (final s in [_monthSlide, _monthOpacity, _yearSlide, _yearOpacity]) {
      s.reduceMotion = reduce;
    }
  }

  @override
  void didUpdateWidget(_Body old) {
    super.didUpdateWidget(old);
    if (old.options.normalized != w.normalized && w.normalized != null) {
      d = w.normalized!;
    }
  }

  @override
  void dispose() {
    _monthSlide.dispose();
    _monthOpacity.dispose();
    _yearSlide.dispose();
    _yearOpacity.dispose();
    super.dispose();
  }

  void change(DateTime next) {
    setState(() => d = next);
    w.onChanged(next);
  }

  void move(int delta) {
    final next = DateTime.utc(d.year, d.month + delta * (months ? 12 : 1));
    if (next.year < w.minYear || next.year > w.maxYear) return;
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    if (!reduce) {
      if (months) {
        _yearSlide
          ..snapTo(delta * 22.0)
          ..animateTo(0.0);
        _yearOpacity
          ..snapTo(0.35)
          ..animateTo(1.0);
      } else {
        _monthSlide
          ..snapTo(delta * 22.0)
          ..animateTo(0.0);
        _monthOpacity
          ..snapTo(0.35)
          ..animateTo(1.0);
      }
    }
    change(w._change(d, year: next.year, month: next.month));
  }

  Widget calendar(BuildContext context) {
    final names = MaterialLocalizations.of(context);
    final colors = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    final start =
        (DateTime.utc(d.year, d.month).weekday - w.firstDayOfWeek) % 7;
    final count = DateTime.utc(d.year, d.month + 1, 0).day;
    final slide = months ? _yearSlide : _monthSlide;
    final op = months ? _yearOpacity : _monthOpacity;
    return SizedBox(
      width: 240,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              AetherIconButton(
                icon: AetherIcons.chevronLeft,
                semanticLabel: 'Previous',
                onPressed: d.year == w.minYear && (months || d.month == 1)
                    ? null
                    : () => move(-1),
              ),
              Expanded(
                child: Center(
                  child: _YmTogglePill(
                    label: months ? '${d.year}' : names.formatMonthYear(d),
                    expanded: months,
                    radius: shapes.sm,
                    colors: colors,
                    reduceMotion: reduce,
                    onTap: () => setState(() => months = !months),
                  ),
                ),
              ),
              AetherIconButton(
                icon: AetherIcons.chevronRight,
                semanticLabel: 'Next',
                onPressed: d.year == w.maxYear && (months || d.month == 12)
                    ? null
                    : () => move(1),
              ),
            ],
          ),
          if (!months)
            SizedBox(
              height: 24,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (int i = 0; i < 7; i++)
                    SizedBox(
                      width: 34,
                      child: Center(
                        child: Text(
                          names.narrowWeekdays[(w.firstDayOfWeek + i) % 7],
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ClipRect(
            child: ListenableBuilder(
              listenable: Listenable.merge([slide, op]),
              builder: (context, child) => Transform.translate(
                key: const ValueKey('calendarKick'),
                offset: Offset(slide.value, 0),
                child: Opacity(opacity: op.value.clamp(0.0, 1.0), child: child),
              ),
              child: _CalendarGrid(
                key: ValueKey(months),
                months: months,
                start: months ? 0 : start,
                count: months ? 12 : count,
                selected: months ? d.month : d.day,
                onPick: (n) {
                  if (months) {
                    months = false;
                    change(w._change(d, month: n));
                  } else {
                    change(w._change(d, day: n));
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _footerText() {
    final clock = w.mode != AetherDateTimeMode.date;
    final date = w.mode != AetherDateTimeMode.time;
    final h = w.use24Hour
        ? d.hour
        : d.hour % 12 == 0
        ? 12
        : d.hour % 12;
    final seconds = w.showSeconds ? ':${_two(d.second)}' : '';
    final period = w.use24Hour ? '' : (d.hour < 12 ? ' AM' : ' PM');
    return [
      if (date) '${d.year}-${_two(d.month)}-${_two(d.day)}',
      if (clock) '${_two(h)}:${_two(d.minute)}$seconds$period',
    ].join('  ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final period = d.hour ~/ 12;
    final showFooter = widget.onClose != null;
    final useTabs = w.mode == AetherDateTimeMode.dateTime && widget.compactTabs;
    final timeColumns = SizedBox(
      width: 212,
      height: 224,
      child: Row(
        children: [
          _TimeColumn(
            'Hour',
            w.use24Hour ? 24 : 12,
            w.use24Hour ? d.hour : d.hour % 12,
            (i) =>
                change(w._change(d, hour: w.use24Hour ? i : i + 12 * period)),
            (i) => _two(!w.use24Hour && i == 0 ? 12 : i),
          ),
          _TimeColumn(
            'Minute',
            (60 / w.minuteStep).ceil(),
            d.minute ~/ w.minuteStep,
            (i) => change(w._change(d, minute: i * w.minuteStep)),
            (i) => _two(i * w.minuteStep),
          ),
          if (w.showSeconds)
            _TimeColumn(
              'Second',
              60,
              d.second,
              (i) => change(w._change(d, second: i)),
              _two,
            ),
          if (!w.use24Hour)
            _AmPmTrack(
              selectedIndex: period,
              onPick: (i) => change(w._change(d, hour: d.hour % 12 + i * 12)),
            ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (useTabs)
          AetherSegmentedControl<int>(
            size: AetherControlSize.small,
            segments: [
              AetherSegment(
                value: 0,
                label: widget.dateTabLabel,
                icon: AetherIcons.calendarToday,
              ),
              AetherSegment(
                value: 1,
                label: widget.timeTabLabel,
                icon: AetherIcons.timer,
              ),
            ],
            value: _compactTab,
            onChanged: (v) => setState(() => _compactTab = v),
          ),
        if (useTabs)
          Center(child: _compactTab == 0 ? calendar(context) : timeColumns)
        else
          Wrap(
            spacing: 14,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              if (w.mode != AetherDateTimeMode.time) calendar(context),
              if (w.mode != AetherDateTimeMode.date) timeColumns,
            ],
          ),
        if (showFooter) ...[
          const AetherDivider(),
          Row(
            spacing: 8,
            children: [
              AetherButton(
                label: w.mode == AetherDateTimeMode.date ? 'Today' : 'Now',
                variant: AetherButtonVariant.text,
                size: AetherControlSize.small,
                onPressed: () {
                  final now = DateTime.now();
                  if (w.mode == AetherDateTimeMode.date) {
                    months = false;
                    change(
                      w._change(
                        d,
                        year: now.year,
                        month: now.month,
                        day: now.day,
                      ),
                    );
                    widget.onClose?.call();
                  } else {
                    change(
                      w._change(
                        d,
                        year: now.year,
                        month: now.month,
                        day: now.day,
                        hour: now.hour,
                        minute: now.minute,
                        second: now.second,
                      ),
                    );
                  }
                },
              ),
              if (w.mode == AetherDateTimeMode.dateTime)
                Expanded(
                  child: Text(
                    _footerText(),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                )
              else
                const Spacer(),
              if (widget.showClearInFooter && w.onClear != null)
                AetherButton(
                  label: w.clearLabel,
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () {
                    widget.onClose?.call();
                    w.onClear?.call();
                  },
                ),
              if (w.mode != AetherDateTimeMode.date)
                AetherButton(
                  label: 'Done',
                  size: AetherControlSize.small,
                  onPressed: widget.onClose,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _YmTogglePill extends StatelessWidget {
  const _YmTogglePill({
    required this.label,
    required this.expanded,
    required this.radius,
    required this.colors,
    required this.reduceMotion,
    required this.onTap,
  });
  final String label;
  final bool expanded, reduceMotion;
  final double radius;
  final AetherColorPalette colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final fg = expanded ? c.onPrimaryContainer : c.onSurface;
    final r = BorderRadius.circular(radius);
    return AetherInteractive(
      onActivate: onTap,
      semanticButton: true,
      semanticLabel: label,
      semanticExpanded: expanded,
      focusRingBorderRadius: r,
      builder: (hovered, pressed, _) => AetherAnimatedColor(
        color: expanded ? c.primaryContainer : Colors.transparent,
        duration: const Duration(milliseconds: 120),
        reduceMotion: reduceMotion,
        builder: (_, bg, child) => Container(
          height: 28,
          decoration: BoxDecoration(color: bg, borderRadius: r),
          child: AetherStateLayer(
            hovered: hovered,
            pressed: pressed,
            color: fg,
            borderRadius: r,
            child: child,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: fg,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              AnimatedRotation(
                turns: expanded ? 0.5 : 0.0,
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: AetherIcon(
                  AetherIcons.expandMore,
                  size: 14,
                  color: expanded ? c.onPrimaryContainer : c.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalendarGrid extends StatefulWidget {
  const _CalendarGrid({
    super.key,
    required this.months,
    required this.start,
    required this.count,
    required this.selected,
    required this.onPick,
  });
  final bool months;
  final int start, count, selected;
  final ValueChanged<int> onPick;
  @override
  State<_CalendarGrid> createState() => _Grid();
}

class _Grid extends State<_CalendarGrid> {
  int get columns => widget.months ? 3 : 7;
  double get width => widget.months ? 80 : 34;
  double get height => widget.months ? 50 : 34;
  int get index => widget.start + widget.selected - 1;
  late final x = AetherSpringController(
    value: index % columns * width,
    spec: _dtSpec(780, 0.66),
  );
  late final y = AetherSpringController(
    value: index ~/ columns * height,
    spec: _dtSpec(780, 0.66),
  );
  late final grab = AetherSpringController(spec: _dtSpec(950, 0.64));
  late final _hover = AetherHoverIndicatorController(
    hideOnSelected: true,
    geometrySpec: _dtSpec(680, 0.72),
    opacitySpec: _dtSpec(1400, 0.90),
  );
  bool _dragging = false;
  int? _pointer;
  int _lastPicked = -1;
  final FocusNode _focus = FocusNode();
  bool _focused = false;
  late int _focusedVal = widget.selected.clamp(1, widget.count);

  bool _isValidCell(int i) =>
      i >= widget.start && i < widget.start + widget.count;

  void _setFocusVal(int next) {
    final clamped = next.clamp(1, widget.count);
    if (_focusedVal != clamped) setState(() => _focusedVal = clamped);
  }

  KeyEventResult _handleGridKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _setFocusVal(_focusedVal - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _setFocusVal(_focusedVal + 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _setFocusVal(_focusedVal - columns);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _setFocusVal(_focusedVal + columns);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _setFocusVal(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _setFocusVal(widget.count);
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space)) {
      widget.onPick(_focusedVal);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  int _cellAt(Offset p) {
    final col = (p.dx / width).floor().clamp(0, columns - 1);
    final maxRows = widget.months ? 4 : 6;
    final row = (p.dy / height).floor().clamp(0, maxRows - 1);
    return row * columns + col;
  }

  void _setDragging(bool active) {
    if (_dragging == active) return;
    _dragging = active;
    _hover.setDragging(active);
    final moveSpec = active ? _dtSpec(1800, 0.92) : _dtSpec(780, 0.66);
    x.updateSpec(moveSpec);
    y.updateSpec(moveSpec);
    grab.updateSpec(active ? _dtSpec(1600, 0.66) : _dtSpec(950, 0.64));
    grab.animateTo(active ? 1.0 : 0.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    for (final s in [x, y, grab]) {
      s.reduceMotion = reduce;
    }
    _hover.reduceMotion = reduce;
  }

  @override
  void didUpdateWidget(_CalendarGrid old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected ||
        old.months != widget.months ||
        old.count != widget.count) {
      _focusedVal = widget.selected.clamp(1, widget.count);
    }
    if (!_dragging) {
      x.updateSpec(_dtSpec(780, 0.66));
      y.updateSpec(_dtSpec(780, 0.66));
      x.animateTo(index % columns * width);
      y.animateTo(index ~/ columns * height);
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    x.dispose();
    y.dispose();
    grab.dispose();
    _hover.dispose();
    super.dispose();
  }

  void _updateDrag(Offset p, {required bool isDown}) {
    final maxW = width * (columns - 1);
    final maxH = height * ((widget.months ? 4 : 6) - 1);
    final i = _cellAt(p);
    if (isDown && !_isValidCell(i)) return;
    if (isDown) _setDragging(true);
    if (!_dragging) return;
    x.animateTo((p.dx - width * 0.5).clamp(0.0, maxW));
    y.animateTo((p.dy - height * 0.5).clamp(0.0, maxH));
    if (_isValidCell(i)) {
      final n = i - widget.start + 1;
      if (n != _lastPicked) {
        _lastPicked = n;
        if (!widget.months) widget.onPick(n);
      }
    }
  }

  void _endDrag(Offset? p) {
    final wasDragging = _dragging;
    int? commitN;
    if (wasDragging && p != null) {
      final i = _cellAt(p);
      if (_isValidCell(i)) commitN = i - widget.start + 1;
    }
    final fallbackN = _lastPicked > 0 ? _lastPicked : null;
    _lastPicked = -1;
    _pointer = null;
    _setDragging(false);
    if (wasDragging) {
      final pick = commitN ?? fallbackN;
      if (pick != null) {
        x.animateTo((widget.start + pick - 1) % columns * width);
        y.animateTo((widget.start + pick - 1) ~/ columns * height);
        widget.onPick(pick);
      } else {
        x.animateTo(index % columns * width);
        y.animateTo(index ~/ columns * height);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    return Focus(
      focusNode: _focus,
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: _handleGridKey,
      child: SizedBox(
        key: ValueKey(widget.months ? 'monthGrid' : 'dayGrid'),
        width: width * columns,
        height: height * (widget.months ? 4 : 6),
        child: CellHover(
          controller: _hover,
          columns: columns,
          count: widget.start + widget.count,
          enabled: _isValidCell,
          selected: (i) => i == index,
          hideOnSelected: true,
          stride: height,
          borderRadius: BorderRadius.circular(shapes.sm),
          child: RawGestureDetector(
            gestures: {
              EagerGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    EagerGestureRecognizer.new,
                    (_) {},
                  ),
            },
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (e) {
                if (_pointer != null) return;
                final i = _cellAt(e.localPosition);
                if (!_isValidCell(i)) return;
                _focus.requestFocus();
                _setFocusVal(i - widget.start + 1);
                _pointer = e.pointer;
                _updateDrag(e.localPosition, isDown: true);
              },
              onPointerMove: (e) {
                if (e.pointer == _pointer) {
                  _updateDrag(e.localPosition, isDown: false);
                }
              },
              onPointerUp: (e) {
                if (e.pointer == _pointer) _endDrag(e.localPosition);
              },
              onPointerCancel: (e) {
                if (e.pointer == _pointer) _endDrag(null);
              },
              child: Stack(
                children: [
                  ListenableBuilder(
                    listenable: Listenable.merge([x, y, grab]),
                    builder: (_, _) {
                      final velX = reduce
                          ? 0.0
                          : math.min(0.08, x.velocity.abs() / 4500.0);
                      final velY = reduce
                          ? 0.0
                          : math.min(0.08, y.velocity.abs() / 4500.0);
                      final grabScale = 1.0 + grab.value * 0.14;
                      return Positioned(
                        left: x.value + 3,
                        top: y.value + 3,
                        width: width - 6,
                        height: height - 6,
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.diagonal3Values(
                            grabScale + velX - velY * 0.5,
                            grabScale + velY - velX * 0.5,
                            1.0,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.primaryContainer,
                              borderRadius: BorderRadius.circular(
                                widget.months ? shapes.sm : 24,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: c.primary.withValues(
                                    alpha: .2 * grab.value.clamp(0, 1),
                                  ),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  for (
                    var i = widget.start;
                    i < widget.start + widget.count;
                    i++
                  )
                    Positioned(
                      left: i % columns * width,
                      top: i ~/ columns * height,
                      width: width,
                      height: height,
                      child: AetherFocusRing(
                        focused:
                            _focused && (i - widget.start + 1) == _focusedVal,
                        borderRadius: BorderRadius.circular(
                          widget.months ? shapes.sm : 24,
                        ),
                        gap: -2,
                        child: Semantics(
                          selected: i == index,
                          button: true,
                          label: widget.months
                              ? const [
                                  'Jan',
                                  'Feb',
                                  'Mar',
                                  'Apr',
                                  'May',
                                  'Jun',
                                  'Jul',
                                  'Aug',
                                  'Sep',
                                  'Oct',
                                  'Nov',
                                  'Dec',
                                ][i]
                              : '${i - widget.start + 1}',
                          onTap: () => widget.onPick(i - widget.start + 1),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: GestureDetector(
                              excludeFromSemantics: true,
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                _focus.requestFocus();
                                _setFocusVal(i - widget.start + 1);
                                widget.onPick(i - widget.start + 1);
                              },
                              child: Center(
                                child: Text(
                                  widget.months
                                      ? const [
                                          'Jan',
                                          'Feb',
                                          'Mar',
                                          'Apr',
                                          'May',
                                          'Jun',
                                          'Jul',
                                          'Aug',
                                          'Sep',
                                          'Oct',
                                          'Nov',
                                          'Dec',
                                        ][i]
                                      : '${i - widget.start + 1}',
                                  style: TextStyle(
                                    color: i == index
                                        ? c.onPrimaryContainer
                                        : c.onSurface,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeColumn extends StatefulWidget {
  const _TimeColumn(this.title, this.count, this.index, this.pick, this.label);
  final String title;
  final int count, index;
  final ValueChanged<int> pick;
  final String Function(int) label;
  final double stride = 28;
  @override
  State<_TimeColumn> createState() => _Time();
}

class _Time extends State<_TimeColumn> {
  late final scroll = ScrollController(
    initialScrollOffset:
        math.max(0, math.min(widget.index - 3, widget.count - 7)) *
        widget.stride,
  );
  late final _pillY = AetherSpringController(
    value: widget.index * widget.stride,
    spec: _dtSpec(780, 0.68),
  );
  late final _grab = AetherSpringController(spec: _dtSpec(950, 0.64));
  late final _hover = AetherHoverIndicatorController(
    hideOnSelected: true,
    geometrySpec: _dtSpec(680, 0.72),
    opacitySpec: _dtSpec(1400, 0.90),
  );
  Timer? timer;
  int? pointer;
  double y = 0;
  bool _dragging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _pillY.reduceMotion = reduce;
    _grab.reduceMotion = reduce;
    _hover.reduceMotion = reduce;
  }

  @override
  void didUpdateWidget(_TimeColumn old) {
    super.didUpdateWidget(old);
    if (!_dragging) {
      _pillY.updateSpec(_dtSpec(780, 0.68));
      _pillY.animateTo(widget.index * widget.stride);
    }
  }

  void _setDragging(bool active) {
    if (_dragging == active) return;
    _dragging = active;
    _hover.setDragging(active);
    _pillY.updateSpec(active ? _dtSpec(1800, 0.92) : _dtSpec(780, 0.68));
    _grab.updateSpec(active ? _dtSpec(1600, 0.66) : _dtSpec(950, 0.64));
    _grab.animateTo(active ? 1.0 : 0.0);
  }

  void scrub(double position) {
    if (!mounted || !scroll.hasClients) return;
    y = position;
    final p = scroll.position;
    final maxDragY = math.max(0.0, (widget.count - 1) * widget.stride);
    _pillY.animateTo((y + p.pixels - widget.stride * 0.5).clamp(0.0, maxDragY));
    final i =
        ((y.clamp(0, p.viewportDimension - .01) + p.pixels) / widget.stride)
            .floor()
            .clamp(0, widget.count - 1);
    if (i != widget.index) widget.pick(i);
    final edge = y < 24 || y > p.viewportDimension - 24;
    if (!edge) {
      timer?.cancel();
      timer = null;
      return;
    }
    timer ??= Timer.periodic(const Duration(milliseconds: 28), (_) {
      if (!mounted || !scroll.hasClients) {
        timer?.cancel();
        timer = null;
        return;
      }
      final pos = scroll.position;
      double delta = 0.0;
      if (y < 24.0) {
        delta = -math.max(2.0, (24.0 - y) * 0.35);
      } else if (y > pos.viewportDimension - 24.0) {
        delta = math.max(2.0, (y - (pos.viewportDimension - 24.0)) * 0.35);
      }
      final next = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
      if (next != pos.pixels) {
        scroll.jumpTo(next);
        scrub(y);
      }
    });
  }

  void stop(int id) {
    if (pointer != id) return;
    pointer = null;
    timer?.cancel();
    timer = null;
    _setDragging(false);
    _pillY.animateTo(widget.index * widget.stride);
  }

  @override
  void dispose() {
    timer?.cancel();
    _pillY.dispose();
    _grab.dispose();
    _hover.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _pickAndScroll(int next) {
    final clamped = next.clamp(0, widget.count - 1);
    if (clamped != widget.index) widget.pick(clamped);
    if (scroll.hasClients) {
      final target = clamped * widget.stride;
      final pos = scroll.position;
      if (target < pos.pixels) {
        scroll.jumpTo(target.clamp(0.0, pos.maxScrollExtent));
      } else if (target + widget.stride > pos.pixels + pos.viewportDimension) {
        scroll.jumpTo(
          (target + widget.stride - pos.viewportDimension).clamp(
            0.0,
            pos.maxScrollExtent,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    return Expanded(
      child: Column(
        children: [
          SizedBox(
            height: 28,
            child: Center(
              child: Text(
                widget.title,
                style: Theme.of(context).textTheme.labelSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(
            child: AetherAdjustable(
              axis: Axis.vertical,
              invertVertical: true,
              coarseMultiplier: 5.0,
              onStep: (delta) => _pickAndScroll(widget.index + delta.round()),
              onHome: () => _pickAndScroll(0),
              onEnd: () => _pickAndScroll(widget.count - 1),
              semanticLabel: widget.title,
              semanticValue: widget.label(widget.index),
              increasedValue: widget.index + 1 < widget.count
                  ? widget.label(widget.index + 1)
                  : null,
              decreasedValue: widget.index > 0
                  ? widget.label(widget.index - 1)
                  : null,
              onIncrease: () => _pickAndScroll(widget.index + 1),
              onDecrease: () => _pickAndScroll(widget.index - 1),
              focusRingBorderRadius: BorderRadius.circular(shapes.sm),
              builder: (_, _) => RawGestureDetector(
                gestures: {
                  EagerGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        EagerGestureRecognizer
                      >(EagerGestureRecognizer.new, (_) {}),
                },
                child: Listener(
                  key: ValueKey(widget.title),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    if (pointer != null) return;
                    pointer = e.pointer;
                    if (scroll.hasClients) scroll.jumpTo(scroll.offset);
                    _setDragging(true);
                    scrub(e.localPosition.dy);
                  },
                  onPointerMove: (e) {
                    if (e.pointer == pointer) scrub(e.localPosition.dy);
                  },
                  onPointerUp: (e) => stop(e.pointer),
                  onPointerCancel: (e) => stop(e.pointer),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: CellHover(
                      controller: _hover,
                      scroll: scroll,
                      count: widget.count,
                      stride: widget.stride,
                      hideOnSelected: true,
                      selected: (i) => i == widget.index,
                      borderRadius: BorderRadius.circular(shapes.sm),
                      child: Stack(
                        clipBehavior: Clip.hardEdge,
                        children: [
                          ListenableBuilder(
                            listenable: Listenable.merge([
                              scroll,
                              _pillY,
                              _grab,
                            ]),
                            builder: (_, _) {
                              final offset = scroll.hasClients
                                  ? scroll.offset
                                  : 0.0;
                              final top = _pillY.value - offset;
                              return Positioned(
                                left: 3,
                                right: 3,
                                top: top,
                                height: widget.stride,
                                child: IgnorePointer(
                                  child: Transform.scale(
                                    scale: 1.0 + _grab.value * 0.10,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: c.primaryContainer,
                                        borderRadius: BorderRadius.circular(
                                          shapes.sm,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          ListView.builder(
                            controller: scroll,
                            physics: const ClampingScrollPhysics(),
                            itemCount: widget.count,
                            itemExtent: widget.stride,
                            itemBuilder: (context, i) => Semantics(
                              selected: i == widget.index,
                              onTap: () => widget.pick(i),
                              child: Center(
                                child: Text(
                                  widget.label(i),
                                  style: TextStyle(
                                    color: i == widget.index
                                        ? c.onPrimaryContainer
                                        : c.onSurface,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AmPmTrack extends StatefulWidget {
  const _AmPmTrack({required this.selectedIndex, required this.onPick});
  final int selectedIndex;
  final ValueChanged<int> onPick;
  @override
  State<_AmPmTrack> createState() => _AmPmTrackState();
}

class _AmPmTrackState extends State<_AmPmTrack> {
  static const _slotH = 31.0;
  late final _pillY = AetherSpringController(
    value: widget.selectedIndex * _slotH,
    spec: _dtSpec(780, 0.68),
  );
  late final _grab = AetherSpringController(spec: _dtSpec(950, 0.64));
  late final _hover = AetherHoverIndicatorController(
    hideOnSelected: true,
    geometrySpec: _dtSpec(680, 0.72),
    opacitySpec: _dtSpec(1400, 0.90),
  );
  bool _dragging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _pillY.reduceMotion = reduce;
    _grab.reduceMotion = reduce;
    _hover.reduceMotion = reduce;
  }

  @override
  void didUpdateWidget(_AmPmTrack old) {
    super.didUpdateWidget(old);
    if (!_dragging) {
      _pillY.updateSpec(_dtSpec(780, 0.68));
      _pillY.animateTo(widget.selectedIndex * _slotH);
    }
  }

  void _setDragging(bool active) {
    if (_dragging == active) return;
    _dragging = active;
    _hover.setDragging(active);
    _pillY.updateSpec(active ? _dtSpec(1800, 0.92) : _dtSpec(780, 0.68));
    _grab.updateSpec(active ? _dtSpec(1600, 0.66) : _dtSpec(950, 0.64));
    _grab.animateTo(active ? 1.0 : 0.0);
  }

  @override
  void dispose() {
    _pillY.dispose();
    _grab.dispose();
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final c = theme.colors;
    final shapes = theme.shapes;
    final dark = theme.brightness == Brightness.dark;
    final hairline = AetherTheme.layoutOf(context).hairline;
    final pillRadius = BorderRadius.circular(math.max(3.0, shapes.sm - 2));
    return SizedBox(
      width: 50,
      child: Column(
        children: [
          SizedBox(
            height: 28,
            child: Center(
              child: Text(
                'Period',
                style: Theme.of(context).textTheme.labelSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          AetherAdjustable(
            axis: Axis.vertical,
            invertVertical: true,
            coarseMultiplier: 1.0,
            onStep: (delta) => widget.onPick(
              (widget.selectedIndex + delta.round()).clamp(0, 1),
            ),
            onHome: () => widget.onPick(0),
            onEnd: () => widget.onPick(1),
            onActivate: () => widget.onPick(widget.selectedIndex == 0 ? 1 : 0),
            semanticLabel: 'Period',
            semanticValue: widget.selectedIndex == 0 ? 'AM' : 'PM',
            increasedValue: 'PM',
            decreasedValue: 'AM',
            onIncrease: () => widget.onPick(1),
            onDecrease: () => widget.onPick(0),
            focusRingBorderRadius: BorderRadius.circular(shapes.sm),
            builder: (_, _) => MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => _hover.pointerEnter(),
              onHover: (e) {
                final idx = e.localPosition.dy < 34 ? 0 : 1;
                _hover.hover(
                  idx,
                  Rect.fromLTWH(3, 3 + idx * _slotH, 42, _slotH),
                  radius: pillRadius,
                  selected: idx == widget.selectedIndex,
                );
              },
              onExit: (_) => _hover.pointerExit(),
              child: RawGestureDetector(
                gestures: {
                  EagerGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        EagerGestureRecognizer
                      >(EagerGestureRecognizer.new, (_) {}),
                },
                child: Listener(
                  key: const ValueKey('Period'),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    _setDragging(true);
                    _pillY.animateTo(
                      (e.localPosition.dy - 18.5).clamp(0.0, _slotH),
                    );
                    widget.onPick(e.localPosition.dy < 34 ? 0 : 1);
                  },
                  onPointerMove: (e) {
                    if (!_dragging) return;
                    _pillY.animateTo(
                      (e.localPosition.dy - 18.5).clamp(0.0, _slotH),
                    );
                    final idx = e.localPosition.dy < 34 ? 0 : 1;
                    if (idx != widget.selectedIndex) widget.onPick(idx);
                  },
                  onPointerUp: (e) {
                    _setDragging(false);
                    final idx = e.localPosition.dy < 34 ? 0 : 1;
                    _pillY.animateTo(idx * _slotH);
                    widget.onPick(idx);
                  },
                  onPointerCancel: (_) {
                    _setDragging(false);
                    _pillY.animateTo(widget.selectedIndex * _slotH);
                  },
                  child: Container(
                    width: 48,
                    height: 68,
                    decoration: BoxDecoration(
                      color: dark
                          ? c.surfaceContainerLowest
                          : c.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(shapes.sm),
                      border: theme.contrastLevel >= 0.8
                          ? Border.all(color: c.outlineVariant, width: hairline)
                          : null,
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: AetherHoverIndicatorLayer(
                            controller: _hover,
                            borderRadius: pillRadius,
                          ),
                        ),
                        ListenableBuilder(
                          listenable: Listenable.merge([_pillY, _grab]),
                          builder: (_, _) => Positioned(
                            left: 3,
                            top: 3 + _pillY.value,
                            width: 42,
                            height: _slotH,
                            child: IgnorePointer(
                              child: Transform.scale(
                                scale: 1.0 + _grab.value * 0.10,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: c.primaryContainer,
                                    borderRadius: pillRadius,
                                    border: Border.all(
                                      color: c.primary,
                                      width: hairline,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        for (var i = 0; i < 2; i++)
                          Positioned(
                            left: 3,
                            top: 3 + i * _slotH,
                            width: 42,
                            height: _slotH,
                            child: Semantics(
                              selected: i == widget.selectedIndex,
                              onTap: () => widget.onPick(i),
                              child: Center(
                                child: Text(
                                  i == 0 ? 'AM' : 'PM',
                                  style: TextStyle(
                                    color: i == widget.selectedIndex
                                        ? c.onPrimaryContainer
                                        : c.onSurface,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
