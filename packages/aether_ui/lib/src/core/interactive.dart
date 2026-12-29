import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../input/haptics.dart';
import '../input/modality.dart';
import '../theme/theme.dart';
import 'focus_ring.dart';
import 'state_layer.dart';

/// Shared interactive accessibility primitive that composes [Semantics],
/// [FocusableActionDetector] (Enter/Space [ActivateIntent]), [AetherFocusRing],
/// and [AetherStateLayer].
///
/// Use this wrapper instead of bare [GestureDetector] for custom interactive
/// controls so they participate in keyboard Tab traversal, show a visible
/// focus ring, respond to Enter/Space activation, and expose WCAG 2.2 SC 4.1.2
/// role and state metadata to assistive technology.
class AetherInteractive extends StatefulWidget {
  const AetherInteractive({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.onLongPress,
    this.onLongPressStart,
    this.onSecondaryTapDown,
    this.label,
    this.hint,
    this.value,
    this.button,
    this.checked,
    this.selected,
    this.toggled,
    this.expanded,
    this.enabled,
    this.excludeSemantics = false,
    this.focusNode,
    this.autofocus = false,
    this.canRequestFocus = true,
    this.onFocusChange,
    this.onHoverChange,
    this.cursor,
    this.hitTestBehavior = HitTestBehavior.opaque,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.superellipse = false,
    this.showFocusRing = true,
    this.focusRingColor,
    this.focusRingWidth,
    this.focusRingGap,
    this.showStateLayer = true,
    this.stateLayerColor,
    this.haptic,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureTapDownCallback? onSecondaryTapDown;

  // Semantic properties (WCAG 2.2 SC 4.1.2)
  final String? label;
  final String? hint;
  final String? value;
  final bool? button;
  final bool? checked;
  final bool? selected;
  final bool? toggled;
  final bool? expanded;
  final bool? enabled;
  final bool excludeSemantics;

  // Focus & pointer configuration
  final FocusNode? focusNode;
  final bool autofocus;
  final bool canRequestFocus;
  final ValueChanged<bool>? onFocusChange;
  final ValueChanged<bool>? onHoverChange;
  final MouseCursor? cursor;
  final HitTestBehavior hitTestBehavior;

  // Visual focus ring & state layer configuration
  final BorderRadius borderRadius;
  final bool superellipse;
  final bool showFocusRing;
  final Color? focusRingColor;
  final double? focusRingWidth;
  final double? focusRingGap;
  final bool showStateLayer;
  final Color? stateLayerColor;
  final AetherHapticStyle? haptic;

  @override
  State<AetherInteractive> createState() => _AetherInteractiveState();
}

class _AetherInteractiveState extends State<AetherInteractive> {
  static const Map<ShortcutActivator, Intent> _shortcuts =
      <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      };

  FocusNode? _ownedFocusNode;
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  FocusNode get _effectiveFocusNode =>
      widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  bool get _isEnabled =>
      widget.enabled ??
      (widget.onTap != null ||
          widget.onDoubleTap != null ||
          widget.onLongPress != null);

  void _syncFocusNodePolicy() {
    if (widget.focusNode == null) {
      _effectiveFocusNode.canRequestFocus =
          _isEnabled && widget.canRequestFocus;
    }
  }

  void _setPressed(bool value) {
    if (_pressed != value && mounted) {
      setState(() => _pressed = value);
    }
  }

  void _activate() {
    if (!_isEnabled || widget.onTap == null) return;
    if (widget.haptic != null) {
      unawaited(AetherHaptics.shared.trigger(widget.haptic!));
    }
    widget.onTap!();
  }

  @override
  void initState() {
    super.initState();
    _syncFocusNodePolicy();
  }

  @override
  void didUpdateWidget(AetherInteractive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode && widget.focusNode != null) {
      _ownedFocusNode?.dispose();
      _ownedFocusNode = null;
    }
    _syncFocusNodePolicy();
    if (!_isEnabled) {
      _hovered = false;
      _pressed = false;
      _focused = false;
    }
  }

  @override
  void dispose() {
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _isEnabled;
    final canFocus = enabled && widget.canRequestFocus;
    final hoverSuppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    final effectiveHovered = enabled && !hoverSuppressed && _hovered;
    final effectivePressed = enabled && _pressed;

    Widget content = widget.child;

    if (widget.showStateLayer) {
      content = AetherStateLayer(
        hovered: effectiveHovered,
        pressed: effectivePressed,
        selected: widget.selected ?? false,
        color: widget.stateLayerColor,
        borderRadius: widget.borderRadius,
        superellipse: widget.superellipse,
        child: content,
      );
    }

    if (widget.showFocusRing) {
      content = AetherFocusRing(
        focused: _focused && enabled,
        borderRadius: widget.borderRadius,
        superellipse: widget.superellipse,
        color: widget.focusRingColor,
        width: widget.focusRingWidth,
        gap: widget.focusRingGap,
        child: content,
      );
    }

    final actions = <Type, Action<Intent>>{
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          _activate();
          return null;
        },
      ),
      ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
        onInvoke: (_) {
          _activate();
          return null;
        },
      ),
    };

    return Semantics(
      container: true,
      excludeSemantics: widget.excludeSemantics,
      label: widget.label,
      hint: widget.hint,
      value: widget.value,
      button: widget.button,
      checked: widget.checked,
      selected: widget.selected,
      toggled: widget.toggled,
      expanded: widget.expanded,
      enabled: enabled,
      focusable: canFocus,
      focused: _focused && enabled,
      onTap: enabled && widget.onTap != null ? _activate : null,
      child: FocusableActionDetector(
        enabled: canFocus,
        focusNode: _effectiveFocusNode,
        autofocus: widget.autofocus,
        mouseCursor:
            widget.cursor ??
            (enabled ? SystemMouseCursors.click : MouseCursor.defer),
        shortcuts: enabled && widget.onTap != null ? _shortcuts : null,
        actions: enabled && widget.onTap != null ? actions : null,
        onShowHoverHighlight: (hovered) {
          if (_hovered != hovered && mounted) {
            setState(() {
              _hovered = hovered;
              if (!hovered) _pressed = false;
            });
            widget.onHoverChange?.call(hovered);
          }
        },
        onFocusChange: (focused) {
          if (_focused != focused && mounted) {
            setState(() {
              _focused = focused;
              if (!focused) _pressed = false;
            });
            widget.onFocusChange?.call(focused);
          }
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: widget.hitTestBehavior,
          onTap: enabled && widget.onTap != null ? _activate : null,
          onDoubleTap: enabled ? widget.onDoubleTap : null,
          onLongPress: enabled ? widget.onLongPress : null,
          onLongPressStart: enabled ? widget.onLongPressStart : null,
          onSecondaryTapDown: enabled ? widget.onSecondaryTapDown : null,
          onTapDown: enabled ? (_) => _setPressed(true) : null,
          onTapUp: enabled ? (_) => _setPressed(false) : null,
          onTapCancel: enabled ? () => _setPressed(false) : null,
          child: content,
        ),
      ),
    );
  }
}
