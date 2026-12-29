import 'dart:math' as math;
import 'dart:ui' show FragmentShader;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../surface_lab.dart';
import '../core/focus_ring.dart';
import '../core/motion_effects.dart';
import '../foundation/icons.dart';
import '../motion/controller.dart';
import '../motion/spring_spec.dart';
import '../motion/viewport_activity.dart';
import '../rendering/runtime_shader.dart';
import '../theme/theme.dart';

class AetherDropZone extends StatefulWidget {
  const AetherDropZone({
    super.key,
    this.acceptedExtensions = const [],
    this.onBrowse,
    this.onChanged,
    this.onRejected,
    this.dragOver = false,
    this.forceFallback = false,
    this.invalid = false,
    this.initialFiles = const [],
  });
  final List<String> acceptedExtensions, initialFiles;
  final VoidCallback? onBrowse;
  final ValueChanged<List<String>>? onChanged, onRejected;

  /// Allows a platform drag adapter to drive the same feedback as DragTarget.
  final bool dragOver, forceFallback, invalid;
  @override
  AetherDropZoneState createState() => AetherDropZoneState();
}

class AetherDropZoneState extends State<AetherDropZone>
    with SingleTickerProviderStateMixin, RuntimeShader<AetherDropZone> {
  final _files = <String>[];
  List<String> get files => List.unmodifiable(_files);
  List<String> _rejected = const [];
  bool _hover = false, _drag = false, _focused = false, _visible = false;
  bool _wasDrag = false, _wasFocused = false, _reduced = false;
  bool get dragOver => _drag || widget.dragOver;
  bool get _effectiveInvalid => widget.invalid || _rejected.isNotEmpty;
  final _focus = FocusNode();
  final _dragBloom = AetherSpringController(
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 560,
      dampingRatio: 0.52,
    ),
  );
  final _focusExpand = AetherSpringController(
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 560,
      dampingRatio: 0.52,
    ),
  );
  final _iconLift = AetherSpringController(
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 620,
      dampingRatio: 0.62,
    ),
  );
  final _shake = AetherShakeController(style: AetherShakeStyle.standard);
  final _tintOpacity = AetherTimedScalar(0);
  AetherTimedColor? _bgColor;
  late final _dash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  /// Triggers the 250 ms 5-segment left-first rejection shake.
  void shake() => _shake.trigger();

  @override
  void initState() {
    super.initState();
    _files.addAll(widget.initialFiles.where(_accept));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = AetherTheme.motionOf(context).reduceMotion;
    _dragBloom.reduceMotion = _reduced;
    _focusExpand.reduceMotion = _reduced;
    _iconLift.reduceMotion = _reduced;
    _shake.reduceMotion = _reduced;
    _tintOpacity.reduceMotion = _reduced;
    _bgColor?.reduceMotion = _reduced;
    _animate();
  }

  @override
  void didUpdateWidget(AetherDropZone oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animate();
  }

  @override
  void dispose() {
    _focus.dispose();
    _dragBloom.dispose();
    _focusExpand.dispose();
    _iconLift.dispose();
    _shake.dispose();
    _tintOpacity.dispose();
    _bgColor?.dispose();
    _dash.dispose();
    super.dispose();
  }

  void _animate() {
    final dragging = dragOver;
    _dragBloom
      ..updateSpec(
        AetherSpringSpec.withStiffnessAndDampingRatio(
          stiffness: dragging ? 520 : 560,
          dampingRatio: dragging ? 0.42 : 0.52,
        ),
      )
      ..animateTo(dragging ? 1.0 : 0.0);
    if (dragging && !_wasDrag && !_reduced && _dragBloom.velocity < 12) {
      _dragBloom.kick(12 - _dragBloom.velocity);
    }
    _wasDrag = dragging;

    _focusExpand
      ..updateSpec(
        AetherSpringSpec.withStiffnessAndDampingRatio(
          stiffness: _focused ? 520 : 560,
          dampingRatio: _focused ? 0.42 : 0.52,
        ),
      )
      ..animateTo(_focused ? 1.0 : 0.0);
    if (_focused && !_wasFocused && !_reduced && _focusExpand.velocity < 12) {
      _focusExpand.kick(12 - _focusExpand.velocity);
    }
    _wasFocused = _focused;

    _iconLift.animateTo(dragging ? 1.0 : 0.0);

    if (_visible) {
      _dragBloom.resume();
      _focusExpand.resume();
      _iconLift.resume();
    } else {
      _dragBloom.pause();
      _focusExpand.pause();
      _iconLift.pause();
    }

    final solid = dragging || _focused || _effectiveInvalid;
    // Keep marching ants animated on hover when dashed border is shown.
    if (_visible && !solid && _hover && !_reduced) {
      if (!_dash.isAnimating) _dash.repeat();
    } else {
      _dash.stop();
    }
  }

  void _over(bool value, {bool hover = false}) {
    setState(() {
      if (hover) {
        _hover = value;
      } else {
        _drag = value;
        if (value) _rejected = const [];
      }
    });
    _animate();
  }

  String _name(String path) => path.split(RegExp(r'[/\\]')).last;
  bool _accept(String path) {
    final name = _name(path).toLowerCase();
    return name.isNotEmpty &&
        (widget.acceptedExtensions.isEmpty ||
            widget.acceptedExtensions.any((ext) {
              final suffix = ext.toLowerCase().replaceFirst(
                RegExp(r'^\*?\.'),
                '',
              );
              return suffix.isNotEmpty &&
                  name.length > suffix.length + 1 &&
                  name.endsWith('.$suffix');
            }));
  }

  void onFilesDropped(Iterable<String> paths) {
    final rejected = <String>[];
    setState(() {
      _drag = false;
      for (final path in paths) {
        if (!_accept(path)) {
          rejected.add(path);
        } else if (!_files.contains(path)) {
          _files.add(path);
        }
      }
      _rejected = List.unmodifiable(rejected);
    });
    _animate();
    if (rejected.isNotEmpty) {
      shake();
      widget.onRejected?.call(_rejected);
    }
    widget.onChanged?.call(files);
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final line = AetherTheme.layoutOf(context).hairline;
    final lab = AetherSurfaceLab.maybeOf(context);
    final shader = shaderFor(
      'aether_dashed_border',
      forceFallback: widget.forceFallback,
    );
    final aa = .7 / View.of(context).devicePixelRatio;
    final invalid = _effectiveInvalid;
    final solid = dragOver || _focused || invalid;
    final targetBg = _hover
        ? c.surfaceContainerHigh
        : (dark ? c.surfaceContainerLow : c.surfaceContainerLowest);
    final bgColor = _bgColor ??= AetherTimedColor(targetBg);
    bgColor
      ..reduceMotion = _reduced
      ..animateTo(
        targetBg,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
      );
    final targetTint = invalid
        ? (dark ? 0.30 : 0.45)
        : (dragOver ? (dark ? 0.34 : 0.48) : 0.0);
    _tintOpacity.animateTo(
      targetTint,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
    final tintColor = invalid ? c.dangerContainer : c.primaryContainer;
    final haloAccent = invalid ? c.semantic.danger.base : c.primary;
    final solidBorder = invalid ? c.semantic.danger.base : c.primary;
    final dashedStroke = _hover ? c.primary : c.outline;
    final badgeBg = invalid
        ? c.dangerContainer
        : (dragOver ? c.primaryContainer : c.surfaceContainerHigh);
    final badgeFg = invalid
        ? c.onDangerContainer
        : (dragOver ? c.onPrimaryContainer : c.primary);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AetherViewportActivity(
          margin: 0,
          onChanged: (visible) {
            _visible = visible;
            _animate();
          },
          child: Focus(
            focusNode: _focus,
            onFocusChange: (v) {
              setState(() => _focused = v);
              _animate();
            },
            onKeyEvent: (_, e) {
              if (e is KeyDownEvent &&
                  (e.logicalKey == LogicalKeyboardKey.enter ||
                      e.logicalKey == LogicalKeyboardKey.space)) {
                widget.onBrowse?.call();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: DragTarget<List<String>>(
              onWillAcceptWithDetails: (_) {
                _over(true);
                return true;
              },
              onLeave: (_) => _over(false),
              onAcceptWithDetails: (d) => onFilesDropped(d.data),
              builder: (_, _, _) => MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => _over(true, hover: true),
                onExit: (_) => _over(false, hover: true),
                child: ListenableBuilder(
                  listenable: _shake,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(_shake.value, 0),
                    child: child,
                  ),
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      _dragBloom,
                      _focusExpand,
                      _tintOpacity,
                      bgColor,
                    ]),
                    builder: (_, child) {
                      final bloomPx = _reduced
                          ? (dragOver ? 2.5 : (_focused ? 2.0 : 0.0))
                          : math.max(
                              _dragBloom.value * 2.5,
                              _focusExpand.value * 2.0,
                            );
                      final haloSpread = _reduced
                          ? ((dragOver || _focused) ? 1.0 : 0.0)
                          : math.max(
                              0.0,
                              math.max(_dragBloom.value, _focusExpand.value),
                            );
                      final dashed = CustomPaint(
                        painter: AetherDashedBorderPainter(
                          _dash,
                          shader,
                          aa,
                          dashedStroke,
                          c.outline,
                          dragOver ? 1.0 : (_dragBloom.value.clamp(0.0, 1.0)),
                          solid: solid,
                          solidBorderColor: solidBorder,
                          borderWidth: line,
                          bloomPx: bloomPx,
                          haloSpread: haloSpread,
                          haloColor: haloAccent.withValues(
                            alpha: dark ? 0.26 : 0.18,
                          ),
                          bgColor: bgColor.value,
                          tintColor: tintColor,
                          tintOpacity: _tintOpacity.value,
                        ),
                        child: child,
                      );
                      return AetherFocusRing(
                        focused: _focused,
                        borderRadius: BorderRadius.circular(18),
                        child: CustomPaint(
                          painter: lab != null && lab.beveled
                              ? AetherSurfaceFinishPainter(
                                  lab: lab,
                                  anchor: context,
                                  borderRadius: BorderRadius.circular(18),
                                  fill: Colors.transparent,
                                  inset: true,
                                  castShadow: false,
                                  paintFill: false,
                                )
                              : null,
                          child: dashed,
                        ),
                      );
                    },
                    child: TextButton(
                      onPressed: widget.onBrowse,
                      style: TextButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        padding: const EdgeInsets.all(24),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListenableBuilder(
                            listenable: _iconLift,
                            builder: (_, badgeChild) {
                              final lift = _reduced
                                  ? (dragOver ? 1.0 : 0.0)
                                  : _iconLift.value;
                              return Transform.translate(
                                offset: Offset(0, -3.0 * lift),
                                child: Transform.scale(
                                  scale: 1.0 + 0.08 * lift,
                                  child: badgeChild,
                                ),
                              );
                            },
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: badgeBg,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                invalid
                                    ? AetherIcons.warning.outline
                                    : AetherIcons.cloudUpload.outline,
                                size: 24,
                                color: badgeFg,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            dragOver
                                ? 'Release to add files'
                                : 'Drop files or click to browse',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (widget.acceptedExtensions.isNotEmpty)
                            Text(
                              widget.acceptedExtensions
                                  .join('  ·  ')
                                  .toUpperCase(),
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(color: c.onSurfaceVariant),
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
        if (_rejected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Unsupported file type — ${_rejected.map(_name).join(', ')}',
              style: TextStyle(color: c.semantic.danger.base),
            ),
          ),
        for (final path in _files)
          Row(
            children: [
              Icon(AetherIcons.fileOpen.outline, size: 18, color: c.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(_name(path), overflow: TextOverflow.ellipsis),
              ),
              IconButton(
                tooltip: 'Remove ${_name(path)}',
                icon: Icon(AetherIcons.close.outline, size: 18),
                onPressed: () {
                  setState(() => _files.remove(path));
                  widget.onChanged?.call(files);
                },
              ),
            ],
          ),
      ],
    );
  }
}

class AetherDashedBorderPainter extends CustomPainter {
  AetherDashedBorderPainter(
    this.phase,
    this.shader,
    this.aa,
    this.accent,
    this.outline,
    this.amount, {
    this.solid = false,
    this.solidBorderColor,
    this.borderWidth = 1.0,
    this.bloomPx = 0.0,
    this.haloSpread = 0.0,
    this.haloColor,
    this.bgColor,
    this.tintColor,
    this.tintOpacity = 0.0,
  }) : super(repaint: phase);
  final Animation<double> phase;
  final Color accent, outline;
  final Color? solidBorderColor, haloColor, bgColor, tintColor;
  final double amount, aa, borderWidth, bloomPx, haloSpread, tintOpacity;
  final bool solid;
  final FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = 18.0 + math.max(0.0, bloomPx) * 0.5;
    final box = RRect.fromRectAndRadius(
      (Offset.zero & size).inflate(bloomPx),
      Radius.circular(radius),
    );
    if (haloSpread > 0.005 && haloColor != null) {
      final halo = box.inflate(3.0 * haloSpread);
      canvas.drawRRect(
        halo.deflate(2.0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..color = haloColor!.withValues(
            alpha: haloColor!.a * math.min(1.0, haloSpread),
          ),
      );
    }
    if (bgColor != null) {
      canvas.drawRRect(box, Paint()..color = bgColor!);
    }
    if (tintOpacity > 0.005 && tintColor != null) {
      canvas.drawRRect(
        box,
        Paint()
          ..color = tintColor!.withValues(alpha: tintColor!.a * tintOpacity),
      );
    }
    if (solid) {
      final border = solidBorderColor ?? accent;
      if (amount > 0) {
        // Preserve outer glow halo on drag-over.
        canvas.drawRRect(
          box.deflate(1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 6
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10)
            ..color = border.withValues(alpha: .36 * amount),
        );
      }
      canvas.drawRRect(
        box.deflate(borderWidth / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..color = border,
      );
      return;
    }
    final effect = shader;
    if (effect != null) {
      effect
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setColor(2, Color.lerp(outline, accent, amount)!)
        ..setColor(6, accent)
        ..setFloat(10, amount)
        ..setFloat(11, phase.value)
        ..setFloat(12, aa);
      canvas.drawRect(
        (Offset.zero & size).inflate(amount > 0 ? 30 : 0),
        Paint()..shader = effect,
      );
      return;
    }
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(1),
          const Radius.circular(18),
        ),
      );
    if (amount > 0) {
      canvas.drawPath(
        path,
        Paint()..color = accent.withValues(alpha: .08 * amount),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10)
          ..color = accent.withValues(alpha: .46 * amount),
      );
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = Color.lerp(outline, accent, amount)!;
    for (final metric in path.computeMetrics()) {
      for (double i = phase.value * 14 - 14; i < metric.length; i += 14) {
        if (i + 7 > 0) canvas.drawPath(metric.extractPath(i, i + 7), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(AetherDashedBorderPainter oldWidget) =>
      oldWidget.shader != shader ||
      oldWidget.aa != aa ||
      oldWidget.amount != amount ||
      oldWidget.accent != accent ||
      oldWidget.outline != outline ||
      oldWidget.phase != phase ||
      oldWidget.solid != solid ||
      oldWidget.solidBorderColor != solidBorderColor ||
      oldWidget.borderWidth != borderWidth ||
      oldWidget.bloomPx != bloomPx ||
      oldWidget.haloSpread != haloSpread ||
      oldWidget.haloColor != haloColor ||
      oldWidget.bgColor != bgColor ||
      oldWidget.tintColor != tintColor ||
      oldWidget.tintOpacity != tintOpacity;
}
