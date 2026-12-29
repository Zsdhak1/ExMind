import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../input/haptics.dart';
import '../input/modality.dart';
import '../theme/theme.dart';
import 'focus_ring.dart';

/// Shared interactive primitive unifying [Focus], keyboard activation
/// (`Enter` / `Space` and optional `Delete` / `Backspace`), pointer hover and
/// press states, [Semantics] annotations, and automatic [AetherFocusRing].
class AetherInteractive extends StatefulWidget {
  const AetherInteractive({
    super.key,
    required this.builder,
    this.onActivate,
    this.onDelete,
    this.onDoubleTap,
    this.onTertiaryTapUp,
    this.onKeyEvent,
    this.onFocusChange,
    this.dragStart,
    this.dragUpdate,
    this.dragEnd,
    this.dragCancel,
    this.focusNode,
    this.autofocus = false,
    this.canRequestFocus = true,
    this.shapeHit = false,
    this.excludeFromSemantics = false,
    this.haptic = AetherHapticStyle.light,
    this.cursor,
    this.showFocusRing = true,
    this.focusRingColor,
    this.focusRingBorderRadius = const BorderRadius.all(Radius.circular(8)),
    this.focusRingGap,
    this.focusRingWidth,
    this.focusRingInvalid = false,
    this.focusRingSuperellipse = false,
    this.focusRingRadiusListenable,
    this.focusRingRadiusResolver,
    this.semanticLabel,
    this.semanticHint,
    this.semanticValue,
    this.semanticButton,
    this.semanticLink,
    this.semanticHeader,
    this.semanticEnabled,
    this.semanticSelected,
    this.semanticChecked,
    this.semanticMixed,
    this.semanticToggled,
    this.semanticExpanded,
    this.semanticReadOnly,
    this.semanticContainer = false,
  });

  /// Builds the visual content given the current `(hovered, pressed, focused)`
  /// interaction state.
  final Widget Function(bool hovered, bool pressed, bool focused) builder;

  /// Invoked on primary tap or keyboard `Enter` / `Space` activation.
  /// When `null`, the control is treated as disabled (unless [onDelete] is set).
  final VoidCallback? onActivate;

  /// Optional callback invoked on `Delete` or `Backspace` while focused.
  final VoidCallback? onDelete;

  /// Optional double-tap callback.
  final VoidCallback? onDoubleTap;

  /// Optional middle-click / tertiary tap callback.
  final GestureTapUpCallback? onTertiaryTapUp;

  /// Optional custom keyboard handler invoked before default `Enter` / `Space`
  /// / `Delete` handling. Return [KeyEventResult.handled] to consume the event.
  final FocusOnKeyEventCallback? onKeyEvent;

  /// Optional focus change listener.
  final ValueChanged<bool>? onFocusChange;

  /// Optional horizontal drag callbacks (for controls such as switches).
  final GestureDragStartCallback? dragStart;
  final GestureDragUpdateCallback? dragUpdate;
  final GestureDragEndCallback? dragEnd;
  final VoidCallback? dragCancel;

  final FocusNode? focusNode;
  final bool autofocus;
  final bool canRequestFocus;
  final bool shapeHit;
  final bool excludeFromSemantics;
  final AetherHapticStyle haptic;
  final MouseCursor? cursor;

  /// Whether to wrap the child in [AetherFocusRing] automatically.
  final bool showFocusRing;
  final Color? focusRingColor;
  final BorderRadius focusRingBorderRadius;
  final double? focusRingGap;
  final double? focusRingWidth;
  final bool focusRingInvalid;
  final bool focusRingSuperellipse;
  final Listenable? focusRingRadiusListenable;
  final BorderRadius Function()? focusRingRadiusResolver;

  /// Optional [Semantics] metadata. When any semantic property is supplied,
  /// [AetherInteractive] wraps its subtree in [Semantics].
  final String? semanticLabel;
  final String? semanticHint;
  final String? semanticValue;
  final bool? semanticButton;
  final bool? semanticLink;
  final bool? semanticHeader;
  final bool? semanticEnabled;
  final bool? semanticSelected;
  final bool? semanticChecked;
  final bool? semanticMixed;
  final bool? semanticToggled;
  final bool? semanticExpanded;
  final bool? semanticReadOnly;
  final bool semanticContainer;

  bool get _hasSemantics =>
      semanticContainer ||
      semanticLabel != null ||
      semanticHint != null ||
      semanticValue != null ||
      semanticButton != null ||
      semanticLink != null ||
      semanticHeader != null ||
      semanticEnabled != null ||
      semanticSelected != null ||
      semanticChecked != null ||
      semanticMixed != null ||
      semanticToggled != null ||
      semanticExpanded != null ||
      semanticReadOnly != null;

  @override
  State<AetherInteractive> createState() => _AetherInteractiveState();
}

class _AetherInteractiveState extends State<AetherInteractive> {
  bool _hover = false;
  bool _pressed = false;
  bool _focus = false;
  bool _externalCanRequestFocus = true;
  bool? _lastWrittenCanRequestFocus;
  final FocusNode _owned = FocusNode();

  FocusNode get _node => widget.focusNode ?? _owned;

  void _press(bool down) {
    if (_pressed != down) setState(() => _pressed = down);
  }

  void _invoke() {
    if (widget.onActivate != null) {
      unawaited(AetherHaptics.shared.trigger(widget.haptic));
      widget.onActivate!();
    }
  }

  @override
  void initState() {
    super.initState();
    _externalCanRequestFocus = widget.focusNode?.canRequestFocus ?? true;
  }

  @override
  void didUpdateWidget(AetherInteractive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      _externalCanRequestFocus = widget.focusNode?.canRequestFocus ?? true;
      _lastWrittenCanRequestFocus = null;
    }
  }

  @override
  void dispose() {
    _owned.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onActivate != null;
    final suppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    if (suppressed) _hover = false;
    if (!enabled) _pressed = false;
    if (widget.focusNode != null &&
        _lastWrittenCanRequestFocus != null &&
        widget.focusNode!.canRequestFocus != _lastWrittenCanRequestFocus) {
      _externalCanRequestFocus = widget.focusNode!.canRequestFocus;
    }
    final allowFocus =
        widget.canRequestFocus &&
        _externalCanRequestFocus &&
        (enabled || widget.onDelete != null || widget.onKeyEvent != null);
    _lastWrittenCanRequestFocus = allowFocus;
    final behavior = widget.shapeHit
        ? HitTestBehavior.deferToChild
        : HitTestBehavior.opaque;
    final effectiveCursor =
        widget.cursor ??
        (enabled ? SystemMouseCursors.click : MouseCursor.defer);

    Widget content = widget.builder(enabled && _hover, _pressed, _focus);
    if (widget.showFocusRing) {
      content = AetherFocusRing(
        focused: _focus,
        color: widget.focusRingColor,
        borderRadius: widget.focusRingBorderRadius,
        gap: widget.focusRingGap,
        width: widget.focusRingWidth,
        invalid: widget.focusRingInvalid,
        superellipse: widget.focusRingSuperellipse,
        radiusListenable: widget.focusRingRadiusListenable,
        radiusResolver: widget.focusRingRadiusResolver,
        child: content,
      );
    }

    Widget interactive = Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      canRequestFocus: allowFocus,
      onFocusChange: (v) {
        if (mounted) {
          setState(() {
            _focus = v;
            if (!v) _pressed = false;
          });
        }
        widget.onFocusChange?.call(v);
      },
      onKeyEvent: (node, event) {
        if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
        if (widget.onKeyEvent != null) {
          final custom = widget.onKeyEvent!(node, event);
          if (custom != KeyEventResult.ignored) return custom;
        }
        final key = event.logicalKey;
        if (widget.onDelete != null &&
            (key == LogicalKeyboardKey.delete ||
                key == LogicalKeyboardKey.backspace)) {
          if (event is KeyDownEvent) {
            unawaited(
              AetherHaptics.shared.trigger(AetherHapticStyle.selection),
            );
            widget.onDelete!();
          }
          return KeyEventResult.handled;
        }
        if (!enabled) return KeyEventResult.ignored;
        if (key != LogicalKeyboardKey.enter &&
            key != LogicalKeyboardKey.space &&
            key != LogicalKeyboardKey.numpadEnter) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent) _press(true);
        if (event is KeyUpEvent && _pressed) {
          _press(false);
          _invoke();
        }
        return KeyEventResult.handled;
      },
      child: MouseRegion(
        hitTestBehavior: behavior,
        cursor: effectiveCursor,
        onEnter: (_) {
          if (!suppressed) setState(() => _hover = true);
        },
        onHover: (_) {
          if (!suppressed && !_hover) setState(() => _hover = true);
        },
        onExit: (_) => setState(() => _hover = false),
        child: Listener(
          behavior: behavior,
          onPointerDown: enabled
              ? (e) {
                  if (e.buttons == kPrimaryButton) {
                    if (allowFocus) _node.requestFocus();
                    _press(true);
                  }
                }
              : null,
          onPointerUp: (_) => _press(false),
          onPointerCancel: (_) => _press(false),
          child: GestureDetector(
            excludeFromSemantics:
                widget.excludeFromSemantics || widget._hasSemantics,
            behavior: behavior,
            onTap: enabled ? _invoke : null,
            onTapCancel: widget.dragStart == null ? () => _press(false) : null,
            onDoubleTap: enabled ? widget.onDoubleTap : null,
            onTertiaryTapUp: widget.onTertiaryTapUp,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: enabled ? widget.dragStart : null,
            onHorizontalDragUpdate: enabled ? widget.dragUpdate : null,
            onHorizontalDragEnd: enabled ? widget.dragEnd : null,
            onHorizontalDragCancel: enabled ? widget.dragCancel : null,
            child: content,
          ),
        ),
      ),
    );

    if (widget._hasSemantics) {
      interactive = Semantics(
        container: widget.semanticContainer,
        label: widget.semanticLabel,
        hint: widget.semanticHint,
        value: widget.semanticValue,
        button: widget.semanticButton,
        link: widget.semanticLink,
        header: widget.semanticHeader,
        enabled: widget.semanticEnabled ?? enabled,
        selected: widget.semanticSelected,
        checked: widget.semanticChecked,
        mixed: widget.semanticMixed,
        toggled: widget.semanticToggled,
        expanded: widget.semanticExpanded,
        readOnly: widget.semanticReadOnly,
        onTap: enabled ? _invoke : null,
        child: interactive,
      );
    }

    return interactive;
  }
}
