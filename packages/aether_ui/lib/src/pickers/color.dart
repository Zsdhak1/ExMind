import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../../surface_lab.dart';
import '../core/motion_effects.dart';
import '../interaction/cell_hover.dart';

enum AetherColorSpace { hsv, hct, rgb }

String _hex(Color c) =>
    '#${c.toARGB32().toRadixString(16).padLeft(8, "0").substring(c.a == 1 ? 2 : 0).toUpperCase()}';

AetherSpringSpec _pickerSpec(double k, double z) =>
    AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: k,
      dampingRatio: z,
    );

class AetherColorPicker extends StatefulWidget {
  static const List<Color> defaultSwatches = [
    Color(0xff2563eb),
    Color(0xff6846db),
    Color(0xffc72a87),
    Color(0xffe34941),
    Color(0xffef9321),
    Color(0xff138860),
    Color(0xff172133),
    Color(0xffffffff),
  ];

  const AetherColorPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.alphaEnabled = true,
    this.referenceBackground,
    this.initialSpace = AetherColorSpace.hsv,
    this.swatches = defaultSwatches,
    this.showSliders = true,
  });
  final Color value;
  final ValueChanged<Color> onChanged;
  final bool alphaEnabled, showSliders;
  final Color? referenceBackground;
  final AetherColorSpace initialSpace;
  final List<Color> swatches;
  @override
  State<AetherColorPicker> createState() => _Picker();
}

class _Picker extends State<AetherColorPicker> {
  static final _hctHueStops = List<Color>.unmodifiable([
    for (int i = 0; i <= 12; i++) Color(Hct.from(i * 30, 80, 60).toInt()),
  ]);
  static final _hsvHueStops = List<Color>.unmodifiable([
    for (int i = 0; i <= 12; i++) HSVColor.fromAHSV(1, i * 30, 1, 1).toColor(),
  ]);
  late AetherColorSpace space = widget.initialSpace;
  late Color color;
  late double hue, u, v;
  bool get hct => space == AetherColorSpace.hct;

  bool _canvasDragging = false,
      _hueDragging = false,
      _alphaDragging = false,
      _swatchDragging = false,
      _hexInvalid = false;
  int _pressedSwatchIdx = -1;

  late final _canvasX = AetherSpringController(spec: _pickerSpec(780, 0.68));
  late final _canvasY = AetherSpringController(spec: _pickerSpec(780, 0.68));
  late final _canvasGrab = AetherSpringController(spec: _pickerSpec(900, 0.60));
  late final _canvasPreview = AetherSpringController(
    spec: _pickerSpec(1200, 0.85),
  );
  late final _huePos = AetherSpringController(spec: _pickerSpec(780, 0.68));
  late final _hueGrab = AetherSpringController(spec: _pickerSpec(900, 0.60));
  late final _alphaPos = AetherSpringController(spec: _pickerSpec(780, 0.68));
  late final _alphaGrab = AetherSpringController(spec: _pickerSpec(900, 0.60));
  late final _swatchGrab = AetherSpringController(spec: _pickerSpec(950, 0.64));
  late final _swatchHover = AetherHoverIndicatorController(
    hideOnSelected: true,
    geometrySpec: _pickerSpec(680, 0.72),
    opacitySpec: _pickerSpec(1400, 0.90),
  );
  final _hexController = AetherTextFieldController();
  final _hexFocus = FocusNode();
  final _swatchFocus = FocusNode();
  bool _swatchFocused = false;
  int _focusedSwatchIdx = 0;

  List<AetherSpringController> get _springs => [
    _canvasX,
    _canvasY,
    _canvasGrab,
    _canvasPreview,
    _huePos,
    _hueGrab,
    _alphaPos,
    _alphaGrab,
    _swatchGrab,
  ];

  @override
  void initState() {
    super.initState();
    sync(widget.value);
    _canvasX.snapTo(u);
    _canvasY.snapTo(1 - v);
    _huePos.snapTo(hue / 360);
    _alphaPos.snapTo(color.a);
    _hexController.text = _hex(color);
    _hexFocus.addListener(_onHexFocusChange);
  }

  void _onHexFocusChange() {
    if (!_hexFocus.hasFocus) {
      setState(() => _hexInvalid = false);
      _hexController.text = _hex(color);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    for (final s in _springs) {
      s.reduceMotion = reduce;
    }
    _swatchHover.reduceMotion = reduce;
  }

  @override
  void didUpdateWidget(AetherColorPicker old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != color ||
        old.alphaEnabled != widget.alphaEnabled) {
      sync(widget.value);
      _animateThumbs();
      if (!_hexFocus.hasFocus) _hexController.text = _hex(color);
    }
  }

  @override
  void dispose() {
    _hexFocus.removeListener(_onHexFocusChange);
    _hexFocus.dispose();
    _swatchFocus.dispose();
    _hexController.dispose();
    _swatchHover.dispose();
    for (final s in _springs) {
      s.dispose();
    }
    super.dispose();
  }

  void sync(Color c) {
    color = widget.alphaEnabled ? c : c.withValues(alpha: 1);
    if (hct) {
      final p = Hct.fromInt(color.toARGB32());
      hue = p.hue;
      u = (p.chroma / 120).clamp(0.0, 1.0);
      v = (p.tone / 100).clamp(0.0, 1.0);
    } else {
      final p = HSVColor.fromColor(color);
      hue = p.hue;
      u = p.saturation;
      v = p.value;
    }
  }

  void _animateThumbs() {
    _canvasX.updateSpec(
      _canvasDragging ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
    _canvasY.updateSpec(
      _canvasDragging ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
    _huePos.updateSpec(
      _hueDragging ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
    _alphaPos.updateSpec(
      _alphaDragging ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
    _canvasX.animateTo(u.clamp(0.0, 1.0));
    _canvasY.animateTo((1 - v).clamp(0.0, 1.0));
    _huePos.animateTo((hue / 360).clamp(0.0, 1.0));
    _alphaPos.animateTo(color.a.clamp(0.0, 1.0));
  }

  void _setCanvasDrag(bool active) {
    if (_canvasDragging == active) return;
    _canvasDragging = active;
    _canvasGrab.updateSpec(
      active ? _pickerSpec(1500, 0.62) : _pickerSpec(900, 0.60),
    );
    _canvasGrab.animateTo(active ? 1.0 : 0.0);
    _canvasPreview.updateSpec(
      active ? _pickerSpec(920, 0.64) : _pickerSpec(1200, 0.85),
    );
    _canvasPreview.animateTo(active ? 1.0 : 0.0);
    _canvasX.updateSpec(
      active ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
    _canvasY.updateSpec(
      active ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
  }

  void _setHueDrag(bool active) {
    if (_hueDragging == active) return;
    _hueDragging = active;
    _hueGrab.updateSpec(
      active ? _pickerSpec(1500, 0.62) : _pickerSpec(900, 0.60),
    );
    _hueGrab.animateTo(active ? 1.0 : 0.0);
    _huePos.updateSpec(
      active ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
  }

  void _setAlphaDrag(bool active) {
    if (_alphaDragging == active) return;
    _alphaDragging = active;
    _alphaGrab.updateSpec(
      active ? _pickerSpec(1500, 0.62) : _pickerSpec(900, 0.60),
    );
    _alphaGrab.animateTo(active ? 1.0 : 0.0);
    _alphaPos.updateSpec(
      active ? _pickerSpec(1800, 0.92) : _pickerSpec(780, 0.68),
    );
  }

  void _setSwatchDrag(bool active) {
    if (_swatchDragging == active) return;
    _swatchDragging = active;
    _swatchHover.setDragging(active);
    _swatchGrab.updateSpec(
      active ? _pickerSpec(1600, 0.66) : _pickerSpec(950, 0.64),
    );
    _swatchGrab.animateTo(active ? 1.0 : 0.0);
  }

  void emit(Color c, {bool updateHexField = true}) {
    setState(() {
      sync(c);
      _hexInvalid = false;
    });
    _animateThumbs();
    if (updateHexField && !_hexFocus.hasFocus) {
      _hexController.text = _hex(color);
    }
    widget.onChanged(color);
  }

  void adjust(double h, double s, double t) {
    setState(() {
      hue = h;
      u = s;
      v = t;
      color = hct
          ? Color(Hct.from(h, s * 120, t * 100).toInt())
                .withValues(alpha: color.a)
          : HSVColor.fromAHSV(color.a, h, s, t).toColor();
      _hexInvalid = false;
    });
    _animateThumbs();
    if (!_hexFocus.hasFocus) _hexController.text = _hex(color);
    widget.onChanged(color);
  }

  void edit(int i, String text) {
    final n = double.tryParse(text);
    if (n == null || !n.isFinite || n < 0) return;
    if (space == AetherColorSpace.rgb) {
      if (n > 255) return;
      emit(
        Color.fromARGB(
          (color.a * 255).round(),
          i == 0 ? n.round() : (color.r * 255).round(),
          i == 1 ? n.round() : (color.g * 255).round(),
          i == 2 ? n.round() : (color.b * 255).round(),
        ),
      );
    } else {
      final max = i == 0
          ? 360
          : i == 1 && hct
          ? 120
          : 100;
      if (n > max) return;
      adjust(i == 0 ? n : hue, i == 1 ? n / max : u, i == 2 ? n / 100 : v);
    }
  }

  bool _isValidHex(String text) {
    final digits = text.trim().replaceFirst(RegExp('^#'), '');
    return RegExp(r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$').hasMatch(digits);
  }

  void hex(String text) {
    final digits = text.trim().replaceFirst(RegExp('^#'), '');
    if (!_isValidHex(text)) {
      setState(() => _hexInvalid = true);
      return;
    }
    emit(
      Color(
        int.parse(digits, radix: 16) | (digits.length == 6 ? 0xff000000 : 0),
      ),
      updateHexField: false,
    );
  }

  void _submitHex(String text) {
    if (!_isValidHex(text)) {
      setState(() => _hexInvalid = true);
      _hexController.shake();
      return;
    }
    hex(text);
    _hexFocus.unfocus();
  }

  Widget _elevationRing({
    required Color fill,
    required double scale,
    required int elevation,
    double size = 16,
    bool showPreview = false,
    double previewProg = 0.0,
  }) {
    final r = size / 2;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Transform.scale(
            scale: scale,
            child: AetherElevationShadow(
              elevation: elevation,
              borderRadius: BorderRadius.circular(r),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fill,
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x55000000),
                      spreadRadius: 1,
                      blurRadius: 0,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (showPreview && previewProg > 0.01)
            Positioned(
              left: (size - 28) * 0.5,
              top: -28 - 10 + (1.0 - previewProg) * 6.0,
              child: IgnorePointer(
                child: Opacity(
                  opacity: previewProg.clamp(0.0, 1.0),
                  child: Transform.scale(
                    alignment: Alignment.bottomCenter,
                    scale: 0.78 + previewProg * 0.22,
                    child: AetherElevationShadow(
                      elevation: 3,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color.withValues(alpha: 1),
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x44000000),
                              spreadRadius: 1,
                              blurRadius: 0,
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

  Widget surface(
    String name,
    double height,
    AetherSpringController xSpring,
    AetherSpringController? ySpring,
    AetherSpringController grabSpring,
    bool isDragging,
    ValueChanged<bool> setDrag,
    Widget fill,
    void Function(double, double) set, {
    bool isCanvas = false,
    Color? thumbColor,
    String? semanticValue,
    String? increasedValue,
    String? decreasedValue,
    ValueChanged<double>? onStep1D,
    ValueChanged<Offset>? onStep2D,
    VoidCallback? onHome,
    VoidCallback? onEnd,
  }) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        void move(Offset point) {
          if (isCanvas) {
            set(
              (point.dx / math.max(1.0, width)).clamp(0.0, 1.0),
              (point.dy / math.max(1.0, height)).clamp(0.0, 1.0),
            );
          } else {
            const pad = 8.0;
            final usable = math.max(1.0, width - 16.0);
            set(((point.dx - pad) / usable).clamp(0.0, 1.0), 0.5);
          }
        }

        final listenable = ySpring == null
            ? Listenable.merge([xSpring, grabSpring])
            : Listenable.merge([
                xSpring,
                ySpring,
                grabSpring,
                if (isCanvas) _canvasPreview,
              ]);
        return AetherAdjustable(
          axis: Axis.horizontal,
          coarseMultiplier: 10.0,
          onStep: onStep1D,
          onStep2D: onStep2D,
          onHome: onHome,
          onEnd: onEnd,
          semanticLabel: name,
          semanticValue: semanticValue,
          increasedValue: increasedValue,
          decreasedValue: decreasedValue,
          focusRingBorderRadius: BorderRadius.circular(isCanvas ? 8 : 6),
          builder: (_, _) => MouseRegion(
            cursor: isCanvas
                ? SystemMouseCursors.precise
                : SystemMouseCursors.click,
            child: RawGestureDetector(
              gestures: {
                EagerGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      EagerGestureRecognizer
                    >(EagerGestureRecognizer.new, (_) {}),
              },
              child: Listener(
                key: ValueKey(name),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  setDrag(true);
                  move(e.localPosition);
                },
                onPointerMove: (e) => move(e.localPosition),
                onPointerUp: (_) => setDrag(false),
                onPointerCancel: (_) => setDrag(false),
                child: SizedBox(
                  height: height,
                  width: width,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(isCanvas ? 8 : 6),
                          child: RepaintBoundary(child: fill),
                        ),
                      ),
                      ListenableBuilder(
                        listenable: listenable,
                        builder: (_, _) {
                          final nx = xSpring.value.clamp(0.0, 1.0);
                          final ny = (ySpring?.value ?? 0.5).clamp(0.0, 1.0);
                          final left = isCanvas
                              ? nx * width - 8.0
                              : nx * math.max(0.0, width - 16.0);
                          final top = isCanvas
                              ? ny * height - 8.0
                              : (height - 16.0) * 0.5;
                          final resolvedFill =
                              thumbColor ??
                              (name == 'Hue'
                                  ? hct
                                        ? Color(Hct.from(hue, 80, 60).toInt())
                                        : HSVColor.fromAHSV(
                                            1,
                                            hue,
                                            1,
                                            1,
                                          ).toColor()
                                  : isCanvas
                                  ? color.withValues(alpha: 1)
                                  : color);
                          return Positioned(
                            left: left,
                            top: top,
                            child: IgnorePointer(
                              child: _elevationRing(
                                fill: resolvedFill,
                                scale: 1.0 + grabSpring.value * 0.22,
                                elevation: isDragging ? 3 : 2,
                                showPreview: isCanvas,
                                previewProg: isCanvas
                                    ? _canvasPreview.value.clamp(0.0, 1.0)
                                    : 0.0,
                              ),
                            ),
                          );
                        },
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
  }

  bool _isSwatchActive(int i) =>
      i >= 0 && i < widget.swatches.length && widget.swatches[i] == color;

  int _swatchIndexAt(Offset pos, double maxWidth, int cols) {
    if (cols <= 0 || widget.swatches.isEmpty) return -1;
    final cellW = maxWidth / cols;
    const cellH = 38.0;
    final col = (pos.dx / cellW).floor();
    final row = (pos.dy / cellH).floor();
    if (col < 0 || col >= cols || row < 0) return -1;
    final idx = row * cols + col;
    return idx >= 0 && idx < widget.swatches.length ? idx : -1;
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final dark = AetherTheme.of(context).brightness == Brightness.dark;
    final ratio = AetherColorMath.contrastRatio(
      color,
      widget.referenceBackground ?? c.surface,
    );
    final grade = ratio >= 7
        ? 'AAA'
        : ratio >= 4.5
        ? 'AA'
        : ratio >= 3
        ? 'AA Large'
        : 'Fail';
    final channels = space == AetherColorSpace.rgb
        ? [color.r * 255, color.g * 255, color.b * 255]
        : [hue, u * (hct ? 120 : 100), v * 100];
    final maxes = space == AetherColorSpace.rgb
        ? [255.0, 255.0, 255.0]
        : [360.0, hct ? 120.0 : 100.0, 100.0];
    final labels = space.name.toUpperCase();
    return SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          AetherSegmentedControl<AetherColorSpace>(
            segments: [
              for (final s in AetherColorSpace.values)
                AetherSegment(value: s, label: s.name.toUpperCase()),
            ],
            value: space,
            onChanged: (s) => setState(() {
              space = s;
              sync(color);
              _animateThumbs();
            }),
          ),
          surface(
            'Plane',
            144,
            _canvasX,
            _canvasY,
            _canvasGrab,
            _canvasDragging,
            _setCanvasDrag,
            CustomPaint(painter: _Plane(hue, hct)),
            (x, y) => adjust(hue, x, 1 - y),
            isCanvas: true,
            semanticValue: hct
                ? 'Hue ${hue.round()}°, Chroma ${(u * 120).round()}, Tone ${(v * 100).round()}%'
                : 'Hue ${hue.round()}°, Saturation ${(u * 100).round()}%, Value ${(v * 100).round()}%',
            increasedValue: hct
                ? 'Hue ${hue.round()}°, Chroma ${math.min(120, (u * 120).round() + 1)}, Tone ${(v * 100).round()}%'
                : 'Hue ${hue.round()}°, Saturation ${math.min(100, (u * 100).round() + 1)}%, Value ${(v * 100).round()}%',
            decreasedValue: hct
                ? 'Hue ${hue.round()}°, Chroma ${math.max(0, (u * 120).round() - 1)}, Tone ${(v * 100).round()}%'
                : 'Hue ${hue.round()}°, Saturation ${math.max(0, (u * 100).round() - 1)}%, Value ${(v * 100).round()}%',
            onStep2D: (d) => adjust(
              hue,
              (u + d.dx * 0.01).clamp(0.0, 1.0),
              (v + d.dy * 0.01).clamp(0.0, 1.0),
            ),
            onHome: () => adjust(hue, 0.0, 0.0),
            onEnd: () => adjust(hue, 1.0, 1.0),
          ),
          surface(
            'Hue',
            16,
            _huePos,
            null,
            _hueGrab,
            _hueDragging,
            _setHueDrag,
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: hct ? _hctHueStops : _hsvHueStops,
                ),
              ),
            ),
            (x, _) => adjust(x * 360, u, v),
            semanticValue: '${hue.round()}°',
            increasedValue: '${math.min(360, hue.round() + 1)}°',
            decreasedValue: '${math.max(0, hue.round() - 1)}°',
            onStep1D: (d) => adjust((hue + d).clamp(0.0, 360.0), u, v),
            onHome: () => adjust(0.0, u, v),
            onEnd: () => adjust(360.0, u, v),
          ),
          if (widget.alphaEnabled)
            surface(
              'Alpha',
              16,
              _alphaPos,
              null,
              _alphaGrab,
              _alphaDragging,
              _setAlphaDrag,
              CustomPaint(
                painter: const _Checker(),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        color.withValues(alpha: 0),
                        color.withValues(alpha: 1),
                      ],
                    ),
                  ),
                ),
              ),
              (x, _) {
                setState(() {
                  color = color.withValues(alpha: x);
                  _hexInvalid = false;
                });
                _animateThumbs();
                if (!_hexFocus.hasFocus) _hexController.text = _hex(color);
                widget.onChanged(color);
              },
              semanticValue: '${(color.a * 100).round()}%',
              increasedValue: '${math.min(100, (color.a * 100).round() + 1)}%',
              decreasedValue: '${math.max(0, (color.a * 100).round() - 1)}%',
              onStep1D: (d) {
                final nextAlpha = (color.a + d * 0.01).clamp(0.0, 1.0);
                setState(() {
                  color = color.withValues(alpha: nextAlpha);
                  _hexInvalid = false;
                });
                _animateThumbs();
                if (!_hexFocus.hasFocus) _hexController.text = _hex(color);
                widget.onChanged(color);
              },
              onHome: () {
                setState(() {
                  color = color.withValues(alpha: 0.0);
                  _hexInvalid = false;
                });
                _animateThumbs();
                if (!_hexFocus.hasFocus) _hexController.text = _hex(color);
                widget.onChanged(color);
              },
              onEnd: () {
                setState(() {
                  color = color.withValues(alpha: 1.0);
                  _hexInvalid = false;
                });
                _animateThumbs();
                if (!_hexFocus.hasFocus) _hexController.text = _hex(color);
                widget.onChanged(color);
              },
            ),
          if (widget.showSliders)
            Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                for (var i = 0; i < 3; i++)
                  Row(
                    spacing: 6,
                    children: [
                      Expanded(
                        child: AetherSlider(
                          key: ValueKey('slider_${labels[i]}'),
                          min: 0,
                          max: maxes[i],
                          divisions: maxes[i].round(),
                          value: channels[i].clamp(0.0, maxes[i]),
                          size: AetherControlSize.small,
                          showValueBubble: false,
                          semanticLabel: '${labels[i]} slider',
                          onChanged: (val) => edit(i, val.round().toString()),
                        ),
                      ),
                      SizedBox(
                        width: 72,
                        child: _Input(
                          key: ValueKey(labels[i]),
                          name: labels[i],
                          value: channels[i].round().toString(),
                          onEdit: (s) => edit(i, s),
                        ),
                      ),
                    ],
                  ),
              ],
            )
          else
            Row(
              spacing: 6,
              children: [
                for (var i = 0; i < 3; i++)
                  Expanded(
                    child: _Input(
                      key: ValueKey(labels[i]),
                      name: labels[i],
                      value: channels[i].round().toString(),
                      onEdit: (s) => edit(i, s),
                    ),
                  ),
              ],
            ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: AetherTextField(
                  key: const ValueKey('Hex'),
                  controller: _hexController,
                  focusNode: _hexFocus,
                  semanticLabel: 'Hex',
                  size: AetherControlSize.small,
                  monospace: true,
                  tabularFigures: true,
                  invalid: _hexInvalid,
                  onChanged: hex,
                  onSubmitted: _submitHex,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: c.primaryContainer,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 10,
                  ),
                  child: Text(
                    '${ratio.toStringAsFixed(2)}:1  $grade',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: c.onPrimaryContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (widget.swatches.isNotEmpty)
            LayoutBuilder(
              builder: (context, box) {
                final cols = (box.maxWidth / 34).floor().clamp(
                  1,
                  widget.swatches.length,
                );
                final cellW = box.maxWidth / cols;
                return CellHover(
                  controller: _swatchHover,
                  count: widget.swatches.length,
                  stride: 38,
                  columns: cols,
                  inset: 0,
                  hideOnSelected: true,
                  selected: _isSwatchActive,
                  showFill: false,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _SwatchHoverRingPainter(
                              hover: _swatchHover,
                              color: c.primary,
                              radius: shapes.sm + 2,
                              cellWidth: cellW,
                            ),
                          ),
                        ),
                      ),
                      Focus(
                        focusNode: _swatchFocus,
                        onFocusChange: (v) =>
                            setState(() => _swatchFocused = v),
                        onKeyEvent: (_, event) {
                          if (event is KeyUpEvent) {
                            return KeyEventResult.ignored;
                          }
                          final len = widget.swatches.length;
                          if (len == 0) return KeyEventResult.ignored;
                          final cur = _focusedSwatchIdx.clamp(0, len - 1);
                          final key = event.logicalKey;
                          if (key == LogicalKeyboardKey.arrowRight) {
                            setState(
                              () => _focusedSwatchIdx = (cur + 1).clamp(
                                0,
                                len - 1,
                              ),
                            );
                            return KeyEventResult.handled;
                          }
                          if (key == LogicalKeyboardKey.arrowLeft) {
                            setState(
                              () => _focusedSwatchIdx = (cur - 1).clamp(
                                0,
                                len - 1,
                              ),
                            );
                            return KeyEventResult.handled;
                          }
                          if (key == LogicalKeyboardKey.arrowDown) {
                            setState(
                              () => _focusedSwatchIdx = (cur + cols).clamp(
                                0,
                                len - 1,
                              ),
                            );
                            return KeyEventResult.handled;
                          }
                          if (key == LogicalKeyboardKey.arrowUp) {
                            setState(
                              () => _focusedSwatchIdx = (cur - cols).clamp(
                                0,
                                len - 1,
                              ),
                            );
                            return KeyEventResult.handled;
                          }
                          if (key == LogicalKeyboardKey.home) {
                            setState(() => _focusedSwatchIdx = 0);
                            return KeyEventResult.handled;
                          }
                          if (key == LogicalKeyboardKey.end) {
                            setState(() => _focusedSwatchIdx = len - 1);
                            return KeyEventResult.handled;
                          }
                          if (event is KeyDownEvent &&
                              (key == LogicalKeyboardKey.enter ||
                                  key == LogicalKeyboardKey.numpadEnter ||
                                  key == LogicalKeyboardKey.space)) {
                            final next = widget.swatches[cur];
                            if (next != color) {
                              emit(next);
                            }
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: (e) {
                            final idx = _swatchIndexAt(
                              e.localPosition,
                              box.maxWidth,
                              cols,
                            );
                            setState(() => _pressedSwatchIdx = idx);
                            if (idx >= 0) {
                              _setSwatchDrag(true);
                              emit(widget.swatches[idx]);
                            }
                          },
                          onPointerMove: (e) {
                            if (!_swatchDragging) return;
                            final idx = _swatchIndexAt(
                              e.localPosition,
                              box.maxWidth,
                              cols,
                            );
                            if (idx >= 0) {
                              if (_pressedSwatchIdx != idx) {
                                setState(() => _pressedSwatchIdx = idx);
                              }
                              if (widget.swatches[idx] != color) {
                                emit(widget.swatches[idx]);
                              }
                            }
                          },
                          onPointerUp: (_) {
                            _setSwatchDrag(false);
                            if (_pressedSwatchIdx != -1) {
                              setState(() => _pressedSwatchIdx = -1);
                            }
                          },
                          onPointerCancel: (_) {
                            _setSwatchDrag(false);
                            if (_pressedSwatchIdx != -1) {
                              setState(() => _pressedSwatchIdx = -1);
                            }
                          },
                          child: Wrap(
                            children: [
                              for (var i = 0; i < widget.swatches.length; i++)
                                Builder(
                                  builder: (_) {
                                    final swatch = widget.swatches[i];
                                    final isActive = swatch == color;
                                    final isPressed = i == _pressedSwatchIdx;
                                    final checkColor =
                                        AetherColorMath.contrastRatio(
                                              swatch,
                                              Colors.white,
                                            ) >=
                                            4.5
                                        ? Colors.white
                                        : const Color(0xFF111827);
                                    return SizedBox(
                                      width: cellW,
                                      height: 38,
                                      child: Semantics(
                                        button: true,
                                        label: _hex(swatch),
                                        selected: isActive,
                                        child: MouseRegion(
                                          cursor: SystemMouseCursors.click,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () => emit(swatch),
                                            child: Center(
                                              child: ListenableBuilder(
                                                listenable: _swatchGrab,
                                                builder: (_, child) => isActive
                                                    ? Transform.scale(
                                                        scale:
                                                            1.0 +
                                                            _swatchGrab.value *
                                                                0.12,
                                                        child: child,
                                                      )
                                                    : AnimatedScale(
                                                        scale: isPressed
                                                            ? 0.92
                                                            : 1.0,
                                                        duration:
                                                            AetherTheme.motionOf(
                                                              context,
                                                            ).reduceMotion
                                                            ? Duration.zero
                                                            : const Duration(
                                                                milliseconds:
                                                                    100,
                                                              ),
                                                        curve:
                                                            Curves.easeOutCubic,
                                                        child: child,
                                                      ),
                                                child: AetherFocusRing(
                                                  focused:
                                                      _swatchFocused &&
                                                      i == _focusedSwatchIdx,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        shapes.sm,
                                                      ),
                                                  child: Container(
                                                    width: 26,
                                                    height: 26,
                                                    decoration: BoxDecoration(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            shapes.sm,
                                                          ),
                                                      color: swatch,
                                                      border: Border.all(
                                                        color: isActive
                                                            ? c.primary
                                                            : (dark
                                                                  ? const Color(
                                                                      0x28FFFFFF,
                                                                    )
                                                                  : const Color(
                                                                      0x22000000,
                                                                    )),
                                                        width: isActive
                                                            ? 2
                                                            : AetherTheme.layoutOf(
                                                                context,
                                                              ).hairline,
                                                      ),
                                                    ),
                                                    child: isActive
                                                        ? Center(
                                                            child: AetherIcon(
                                                              AetherIcons.check,
                                                              size: 14,
                                                              color: checkColor,
                                                            ),
                                                          )
                                                        : null,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _SwatchHoverRingPainter extends CustomPainter {
  _SwatchHoverRingPainter({
    required this.hover,
    required this.color,
    required this.radius,
    required this.cellWidth,
  }) : super(repaint: hover);
  final AetherHoverIndicatorController hover;
  final Color color;
  final double radius, cellWidth;
  @override
  void paint(Canvas canvas, Size size) {
    final op = hover.opacity;
    final rect = hover.rect;
    if (op <= 0.005 || rect == null || rect.isEmpty) return;
    final chipRect = Rect.fromCenter(
      center: rect.center,
      width: 26,
      height: 26,
    ).inflate(3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(chipRect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: color.a * op * 0.72),
    );
  }

  @override
  bool shouldRepaint(_SwatchHoverRingPainter old) =>
      old.hover != hover ||
      old.color != color ||
      old.radius != radius ||
      old.cellWidth != cellWidth;
}

class _Input extends StatefulWidget {
  const _Input({
    super.key,
    required this.name,
    required this.value,
    required this.onEdit,
  });
  final String name, value;
  final ValueChanged<String> onEdit;
  @override
  State<_Input> createState() => _InputState();
}

class _InputState extends State<_Input> {
  late final text = TextEditingController(text: widget.value);
  final focus = FocusNode();
  @override
  void initState() {
    super.initState();
    focus.addListener(reset);
  }

  void reset() {
    if (!focus.hasFocus) text.text = widget.value;
  }

  @override
  void didUpdateWidget(_Input old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) reset();
  }

  @override
  void dispose() {
    focus.dispose();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AetherTextField(
    controller: text,
    focusNode: focus,
    semanticLabel: widget.name,
    prefix: widget.name == 'Hex' ? null : '${widget.name} ',
    size: AetherControlSize.small,
    tabularFigures: true,
    onChanged: widget.onEdit,
    onSubmitted: (_) => focus.unfocus(),
  );
}

class _Checker extends CustomPainter {
  const _Checker();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(Colors.white, BlendMode.srcOver);
    final paint = Paint()..color = const Color(0xffc9c9c9);
    for (int y = 0; y < size.height; y += 6) {
      for (int x = (y ~/ 6 % 2) * 6; x < size.width; x += 12) {
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 6, 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Checker old) => false;
}

class _Plane extends CustomPainter {
  const _Plane(this.hue, this.hct);
  final double hue;
  final bool hct;

  static const int _hctRows = 36;
  static const int _hctCols = 8;
  static const int _cacheLimit = 16;
  static final _hctCache = <int, List<List<Color>>>{};

  static List<List<Color>> _scanlinesFor(int roundedHue) {
    final cached = _hctCache.remove(roundedHue);
    if (cached != null) {
      _hctCache[roundedHue] = cached;
      return cached;
    }
    final h = roundedHue.toDouble();
    final rows = List<List<Color>>.generate(_hctRows, (row) {
      final tone = 100.0 * (1.0 - row / (_hctRows - 1));
      return List<Color>.generate(
        _hctCols + 1,
        (col) => Color(Hct.from(h, col * (120.0 / _hctCols), tone).toInt()),
        growable: false,
      );
    }, growable: false);
    _hctCache[roundedHue] = rows;
    if (_hctCache.length > _cacheLimit) {
      _hctCache.remove(_hctCache.keys.first);
    }
    return rows;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    if (!hct) {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = LinearGradient(
            colors: [Colors.white, HSVColor.fromAHSV(1, hue, 1, 1).toColor()],
          ).createShader(bounds),
      );
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black],
          ).createShader(bounds),
      );
      return;
    }
    // Sample the HCT gamut at fixed integer hue using cached scanline stops.
    final rows = _scanlinesFor(hue.round() % 360);
    final step = size.height / _hctRows;
    for (var r = 0; r < _hctRows; r++) {
      final y = r * step;
      final strip = Rect.fromLTWH(0, y, size.width, step + 0.5);
      canvas.drawRect(
        strip,
        Paint()..shader = LinearGradient(colors: rows[r]).createShader(strip),
      );
    }
  }

  @override
  bool shouldRepaint(_Plane old) =>
      old.hct != hct ||
      (hct ? old.hue.round() % 360 != hue.round() % 360 : old.hue != hue);
}

class _DiagonalSlash extends CustomPainter {
  const _DiagonalSlash(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(2, size.height - 2),
      Offset(size.width - 2, 2),
      Paint()
        ..color = color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_DiagonalSlash old) => old.color != color;
}

class AetherColorWell extends StatefulWidget {
  const AetherColorWell({
    super.key,
    required this.value,
    required this.onChanged,
    this.alphaEnabled = true,
    this.referenceBackground,
    this.showHex = true,
    this.size = AetherControlSize.standard,
    this.swatches,
    this.onClear,
    this.clearLabel = 'Reset',
    this.isDefault = false,
    this.invalid = false,
  });
  final Color value;
  final ValueChanged<Color> onChanged;
  final bool alphaEnabled, showHex, isDefault, invalid;
  final Color? referenceBackground;
  final AetherControlSize size;
  final List<Color>? swatches;
  final VoidCallback? onClear;
  final String clearLabel;
  @override
  State<AetherColorWell> createState() => _Well();
}

class _Well extends State<AetherColorWell> {
  final handle = AetherOverlayController();
  bool focused = false, hovered = false, pressed = false, opened = false;
  late final _focusExpand = AetherSpringController(
    spec: _pickerSpec(560, 0.52),
  );
  late final _press = AetherSpringController(spec: _pickerSpec(900, 0.62));
  late final _chevron = AetherSpringController(spec: _pickerSpec(560, 0.56));
  final _stateOpacity = AetherTimedScalar(0.0);
  AetherTimedColor? _bgColor, _borderColor;
  bool _wasActive = false, _primed = false;

  void _syncActive() {
    final active = focused || opened;
    _focusExpand.updateSpec(
      active ? _pickerSpec(520, 0.42) : _pickerSpec(560, 0.52),
    );
    if (active && !_wasActive && !_focusExpand.reduceMotion) {
      _focusExpand.kick(math.max(0.0, 12.0 - _focusExpand.velocity));
    }
    _wasActive = active;
    _focusExpand.animateTo(active ? 1.0 : 0.0);
  }

  void _setPressed(bool down) {
    if (pressed == down) return;
    setState(() => pressed = down);
    _press.updateSpec(down ? _pickerSpec(1600, 0.85) : _pickerSpec(900, 0.62));
    _press.animateTo(down ? 1.0 : 0.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _focusExpand.reduceMotion = reduce;
    _press.reduceMotion = reduce;
    _chevron.reduceMotion = reduce;
    _stateOpacity.reduceMotion = reduce;
    _bgColor?.reduceMotion = reduce;
    _borderColor?.reduceMotion = reduce;
  }

  @override
  void dispose() {
    _focusExpand.dispose();
    _press.dispose();
    _chevron.dispose();
    _stateOpacity.dispose();
    _bgColor?.dispose();
    _borderColor?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = focused || opened;
    final theme = AetherTheme.of(context);
    final c = theme.colors;
    final m = theme.metrics;
    final dark = theme.brightness == Brightness.dark;
    final line = AetherTheme.layoutOf(context).hairline;
    final h = widget.size.height(m);
    final baseRadius = widget.size == AetherControlSize.small ? 8.0 : 10.0;
    final swatchSize = widget.showHex
        ? (h - 10).clamp(16.0, 24.0)
        : math.max(12.0, h - 8);
    final color = widget.alphaEnabled
        ? widget.value
        : widget.value.withValues(alpha: 1);

    final bgTarget = dark ? c.surfaceContainerLow : c.surfaceContainerLowest;
    final borderTarget = widget.invalid
        ? c.danger
        : active
        ? c.primary
        : hovered
        ? c.outline
        : c.outlineVariant;
    _bgColor ??= AetherTimedColor(bgTarget);
    _borderColor ??= AetherTimedColor(borderTarget);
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
    final stateTarget = pressed
        ? 0.12
        : hovered
        ? 0.08
        : 0.0;
    if (!_primed) {
      _primed = true;
      _stateOpacity.snapTo(stateTarget);
    } else {
      _stateOpacity.animateTo(
        stateTarget,
        duration: Duration(milliseconds: pressed ? 60 : 120),
        curve: Curves.easeOutCubic,
      );
    }

    final swatchBox = ClipRRect(
      borderRadius: BorderRadius.circular(
        widget.size == AetherControlSize.small ? 5 : 6,
      ),
      child: CustomPaint(
        painter: const _Checker(),
        foregroundPainter: widget.isDefault ? _DiagonalSlash(c.danger) : null,
        child: Container(
          width: swatchSize,
          height: swatchSize,
          decoration: BoxDecoration(
            color: widget.isDefault ? Colors.transparent : color,
            border: Border.all(
              color: c.outlineVariant.withValues(alpha: .7),
              width: line,
            ),
            borderRadius: BorderRadius.circular(
              widget.size == AetherControlSize.small ? 5 : 6,
            ),
          ),
        ),
      ),
    );
    final triggerContent = widget.showHex
        ? Padding(
            padding: EdgeInsets.symmetric(
              horizontal: widget.size == AetherControlSize.small ? 6 : 10,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: widget.size == AetherControlSize.small ? 6 : 8,
              children: [
                swatchBox,
                Text(
                  _hex(color),
                  style: AetherTheme.typographyOf(context)
                      .style(widget.size.body)
                      .copyWith(
                        color: c.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
                ListenableBuilder(
                  listenable: _chevron,
                  builder: (_, child) => Transform.rotate(
                    angle: _chevron.value * math.pi / 180.0,
                    child: child,
                  ),
                  child: AetherIcon(
                    AetherIcons.expandMore,
                    size: widget.size == AetherControlSize.small ? 14 : 16,
                    color: c.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        : Center(child: swatchBox);
    final lab = AetherSurfaceLab.maybeOf(context);
    final haloAccent = widget.invalid ? c.danger : c.primary;
    final haloColor = haloAccent.withValues(alpha: dark ? 0.26 : 0.18);

    return AetherPopover(
      controller: handle,
      width: 352,
      maxHeight: widget.onClear == null ? 560 : 608,
      preferredEdge: AetherPopoverEdge.auto,
      showArrow: true,
      onChanged: (v) {
        setState(() => opened = v);
        _chevron.animateTo(v ? 180.0 : 0.0);
        _syncActive();
      },
      trigger: (_, open) => Semantics(
        button: true,
        label: widget.isDefault ? widget.clearLabel : _hex(color),
        child: Focus(
          onFocusChange: (v) {
            setState(() => focused = v);
            _syncActive();
          },
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                    event.logicalKey == LogicalKeyboardKey.space ||
                    (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                        !opened))) {
              open();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => hovered = true),
            onExit: (_) {
              setState(() => hovered = false);
              _setPressed(false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapDown: (_) => _setPressed(true),
              onTapUp: (_) => _setPressed(false),
              onTapCancel: () => _setPressed(false),
              onTap: open,
              child: AetherFocusRing(
                focused: focused,
                borderRadius: BorderRadius.circular(baseRadius),
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    _focusExpand,
                    _press,
                    _bgColor!,
                    _borderColor!,
                    _stateOpacity,
                  ]),
                  builder: (_, child) {
                    final scale = 1.0 - _press.value * 0.025;
                    final exp = _focusExpand.value * 2.0;
                    final bgR = baseRadius + math.max(0.0, exp) * 0.5;
                    return Transform.scale(
                      scale: scale,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: -exp,
                            top: -exp,
                            right: -exp,
                            bottom: -exp,
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _WellFocusHaloPainter(
                                  spread: math.max(0.0, _focusExpand.value),
                                  radius: bgR,
                                  haloColor: haloColor,
                                ),
                                child: AetherSurfaceBox(
                                  lab: lab,
                                  borderRadius: BorderRadius.circular(bgR),
                                  fill: _bgColor!.value,
                                  borderColor: _borderColor!.value,
                                  borderWidth: line,
                                  height: .65,
                                  travel: pressed ? -0.8 : 0.0,
                                  child: CustomPaint(
                                    painter: _WellStatePainter(
                                      opacity: _stateOpacity.value,
                                      color: c.onSurface,
                                      radius: BorderRadius.circular(bgR),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          child!,
                        ],
                      ),
                    );
                  },
                  child: SizedBox(
                    height: h,
                    width: widget.showHex ? null : h,
                    child: triggerContent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      contentBuilder: (_) {
        final picker = AetherColorPicker(
          value: color,
          onChanged: widget.onChanged,
          alphaEnabled: widget.alphaEnabled,
          referenceBackground: widget.referenceBackground,
          swatches: widget.swatches ?? AetherColorPicker.defaultSwatches,
        );
        final clear = widget.onClear;
        if (clear == null) return picker;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            picker,
            Align(
              alignment: Alignment.centerRight,
              child: AetherButton(
                label: widget.clearLabel,
                leadingIcon: AetherIcons.restartAlt,
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: () {
                  handle.close();
                  clear();
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _WellFocusHaloPainter extends CustomPainter {
  const _WellFocusHaloPainter({
    required this.spread,
    required this.radius,
    required this.haloColor,
  });
  final double spread, radius;
  final Color haloColor;
  @override
  void paint(Canvas canvas, Size size) {
    final op = math.min(1.0, spread);
    if (op <= 0.005) return;
    final rect = (Offset.zero & size).inflate(3.0 * spread);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius + 3.0 * spread)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = haloColor.withValues(alpha: haloColor.a * op),
    );
  }

  @override
  bool shouldRepaint(_WellFocusHaloPainter old) =>
      old.spread != spread ||
      old.radius != radius ||
      old.haloColor != haloColor;
}

class _WellStatePainter extends CustomPainter {
  const _WellStatePainter({
    required this.opacity,
    required this.color,
    required this.radius,
  });
  final double opacity;
  final Color color;
  final BorderRadius radius;
  @override
  void paint(Canvas canvas, Size size) {
    final a = opacity.clamp(0.0, 0.16);
    if (a <= 0.0005 || color.a <= 0) return;
    canvas.drawRRect(
      radius.toRRect(Offset.zero & size),
      Paint()..color = color.withValues(alpha: color.a * a),
    );
  }

  @override
  bool shouldRepaint(_WellStatePainter old) =>
      old.opacity != opacity || old.color != color || old.radius != radius;
}
