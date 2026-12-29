import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'edge_painter.dart' show CanvasCameraNotifier;

/// 点阵参考网格的三级互斥细节层级（LOD Tier）。
enum DotGridTier {
  /// 最细一级（当前倍频仅在细网格出现的点，随缩放从 0 平滑淡入至中级初始态）。
  fine,

  /// 中级参考点（每隔 2 格且非主参考点，随缩放平滑过渡到主参考点强度与半径）。
  mid,

  /// 主参考点（每隔 4 格，在跨倍频切换时保持恒定锚点强度与半径）。
  major,
}

/// 缩放自适应点阵网格的不可变配置参数。
@immutable
class DotGridLodConfig {
  const DotGridLodConfig({
    this.baseWorldStep = 28.0,
    this.minFineScreenStep = 18.0,
    this.minFineRadius = 0.85,
    this.midMinRadius = 1.15,
    this.majorRadius = 1.45,
    this.midMinAlpha = 0.68,
    this.majorAlpha = 1.0,
  }) : assert(baseWorldStep > 0),
       assert(minFineScreenStep > 0),
       assert(minFineRadius > 0),
       assert(midMinRadius >= minFineRadius),
       assert(majorRadius >= midMinRadius),
       assert(midMinAlpha > 0 && midMinAlpha <= majorAlpha),
       assert(majorAlpha <= 1.0);

  /// 100% 缩放基准下的世界坐标步长（与导图布局网格对齐）。
  final double baseWorldStep;

  /// 细网格在屏幕逻辑像素中的最小间距 `D_min`；细网格间距始终落在 `[D_min, 2 * D_min)`。
  final double minFineScreenStep;

  /// 细网格刚淡入时的起始半径（逻辑像素）。
  final double minFineRadius;

  /// 细网格满权重 / 中级网格起始半径（逻辑像素，确保跨倍频连续）。
  final double midMinRadius;

  /// 主参考点半径（逻辑像素，亦是中级网格过渡终点）。
  final double majorRadius;

  /// 细网格满权重 / 中级网格起始不透明度权重（相对 `dotColor.a`）。
  final double midMinAlpha;

  /// 主参考点不透明度权重（相对 `dotColor.a`）。
  final double majorAlpha;
}

/// 指定缩放比例下的连续多级 LOD 参数快照（支持任意正有限缩放值 `(0, +∞)`）。
///
/// 数学不变量：
/// 1. 设 `u = log2(baseWorldStep * scale / minFineScreenStep)`，
///    取 `octaveLevel = -floor(u)`、`phase = u - floor(u) ∈ [0, 1)`，
///    则 `fineWorldStep = baseWorldStep * 2^octaveLevel`，
///    `fineScreenStep = fineWorldStep * scale ∈ [D_min, 2 * D_min)`。
/// 2. 三个层级（`fine` / `mid` / `major`，对应步长 `1x` / `2x` / `4x`）严格互斥，无重复叠绘。
/// 3. 使用 C¹ 平滑曲线 `w = phase^2 * (3 - 2 * phase)` 插值：
///    - 跨倍频边界时：`fine(0+) = 0` ↔ 消失；`mid(0+) == fine(1-)`；`major(0+) == mid(1-) == major(1-)`；
///    - 不仅数值连续，一阶导数也为 0，彻底消除切换跳变（popping）与闪烁。
@immutable
class DotGridLod {
  const DotGridLod({
    required this.scale,
    required this.octaveLevel,
    required this.phase,
    required this.blend,
    required this.fineWorldStep,
    required this.midWorldStep,
    required this.majorWorldStep,
    required this.fineScreenStep,
    required this.midScreenStep,
    required this.majorScreenStep,
    required this.fineAlpha,
    required this.midAlpha,
    required this.majorAlpha,
    required this.fineRadius,
    required this.midRadius,
    required this.majorRadius,
  });

  final double scale;

  /// 整数倍频层级 `k`（缩放越小 `k` 越大，缩放越大 `k` 越小；无上下界截断）。
  final int octaveLevel;

  /// 当前倍频内归一化进度 `t ∈ [0, 1)`。
  final double phase;

  /// C¹ smoothstep 权重 `w = t^2 * (3 - 2t) ∈ [0, 1]`。
  final double blend;

  final double fineWorldStep;
  final double midWorldStep;
  final double majorWorldStep;

  final double fineScreenStep;
  final double midScreenStep;
  final double majorScreenStep;

  final double fineAlpha;
  final double midAlpha;
  final double majorAlpha;

  final double fineRadius;
  final double midRadius;
  final double majorRadius;

  static const double _ln2 = math.ln2;

  /// 为任意正有限缩放比例计算连续 LOD 参数。
  factory DotGridLod.compute(
    double scale, {
    DotGridLodConfig config = const DotGridLodConfig(),
  }) {
    final safeScale =
        (scale.isFinite && scale > 0) ? scale : 1.0;
    final ratio = (config.baseWorldStep * safeScale) / config.minFineScreenStep;
    final u = math.log(ratio) / _ln2;
    final floorU = u.floor();
    final octaveLevel = -floorU;
    final phase = (u - floorU).clamp(0.0, 1.0);
    final blend = phase * phase * (3.0 - 2.0 * phase);

    final fineWorldStep = config.baseWorldStep * math.pow(2.0, octaveLevel);
    final midWorldStep = fineWorldStep * 2.0;
    final majorWorldStep = fineWorldStep * 4.0;

    final fineScreenStep = fineWorldStep * safeScale;
    final midScreenStep = fineScreenStep * 2.0;
    final majorScreenStep = fineScreenStep * 4.0;

    final fineAlpha = config.midMinAlpha * blend;
    final midAlpha =
        config.midMinAlpha + (config.majorAlpha - config.midMinAlpha) * blend;
    final majorAlpha = config.majorAlpha;

    final fineRadius =
        config.minFineRadius + (config.midMinRadius - config.minFineRadius) * blend;
    final midRadius =
        config.midMinRadius + (config.majorRadius - config.midMinRadius) * blend;
    final majorRadius = config.majorRadius;

    return DotGridLod(
      scale: safeScale,
      octaveLevel: octaveLevel,
      phase: phase,
      blend: blend,
      fineWorldStep: fineWorldStep,
      midWorldStep: midWorldStep,
      majorWorldStep: majorWorldStep,
      fineScreenStep: fineScreenStep,
      midScreenStep: midScreenStep,
      majorScreenStep: majorScreenStep,
      fineAlpha: fineAlpha,
      midAlpha: midAlpha,
      majorAlpha: majorAlpha,
      fineRadius: fineRadius,
      midRadius: midRadius,
      majorRadius: majorRadius,
    );
  }

  /// 将任意平移量在 float64 下折算到主网格周期 `[0, majorScreenStep)` 内。
  ///
  /// 因 `majorScreenStep == 4 * fineScreenStep`，该折算严格保留所有细/中/主网格点
  /// 模 2 与模 4 的整数相位关系，同时杜绝大平移量下的 float32 精度损失与相位漂移。
  static double positiveMod(double value, double modulus) {
    final r = value % modulus;
    return r < 0 ? r + modulus : r;
  }

  /// 返回折算后的主网格屏幕原点（位于 `[0, majorScreenStep)`）。
  Offset wrappedMajorOrigin(Offset pan) => Offset(
        positiveMod(pan.dx, majorScreenStep),
        positiveMod(pan.dy, majorScreenStep),
      );

  /// 给定任意世界坐标点，计算其在本 LOD 下的所属层级、不透明度权重与半径（供测试验证跨边界连续性）。
  ({DotGridTier? tier, double alpha, double radius}) evaluateWorldPoint(
    Offset worldPos, {
    double epsilon = 1e-6,
  }) {
    final gx = worldPos.dx / fineWorldStep;
    final gy = worldPos.dy / fineWorldStep;
    final ix = gx.round();
    final iy = gy.round();
    if ((gx - ix).abs() > epsilon || (gy - iy).abs() > epsilon) {
      return (tier: null, alpha: 0.0, radius: 0.0);
    }
    if ((ix & 3) == 0 && (iy & 3) == 0) {
      return (tier: DotGridTier.major, alpha: majorAlpha, radius: majorRadius);
    }
    if ((ix & 1) == 0 && (iy & 1) == 0) {
      return (tier: DotGridTier.mid, alpha: midAlpha, radius: midRadius);
    }
    return (tier: DotGridTier.fine, alpha: fineAlpha, radius: fineRadius);
  }

  /// 计算指定视口尺寸内回退路径所需绘制的最大点阵数量（用于验证跨任意缩放的恒定性能上界）。
  int estimateVisiblePointCount(Size viewportSize, Offset pan) {
    if (viewportSize.isEmpty) return 0;
    final origin = wrappedMajorOrigin(pan);
    final margin = majorRadius + 2.0;
    final minIx = ((-origin.dx - margin) / fineScreenStep).floor();
    final maxIx = ((viewportSize.width - origin.dx + margin) / fineScreenStep).ceil();
    final minIy = ((-origin.dy - margin) / fineScreenStep).floor();
    final maxIy = ((viewportSize.height - origin.dy + margin) / fineScreenStep).ceil();
    final cols = math.max(0, maxIx - minIx + 1);
    final rows = math.max(0, maxIy - minIy + 1);
    return cols * rows;
  }
}

/// 共享 GLSL 点阵着色器程序缓存（全局仅编译一次，每个视图独立持有 uniform 实例并负责销毁）。
class DotGridShaderProgramCache {
  static const String assetPath = 'shaders/dot_grid.frag';

  static Future<ui.FragmentProgram>? _pending;
  static ui.FragmentProgram? _ready;

  static ui.FragmentProgram? get readyProgram => _ready;

  static Future<ui.FragmentProgram> load() {
    if (_ready != null) return Future<ui.FragmentProgram>.value(_ready!);
    return _pending ??= ui.FragmentProgram.fromAsset(assetPath).then(
      (program) {
        _ready = program;
        return program;
      },
      onError: (Object error, StackTrace stack) {
        _pending = null;
        throw error;
      },
    );
  }
}

/// 挂载到画布底层的缩放自适应点阵参考网格组件：
/// - 桌面 / Web 运行时优先使用预编译 GLSL 片段着色器（全屏仅 1 次 GPU 绘制调用，O(1) 恒定帧开销）；
/// - 着色器加载前或无着色器环境（如无头测试）无缝使用零堆分配 `drawRawPoints` 同构回退路径，
///   二者共享完全一致的 `DotGridLod` 数学模型与 float64 相位折算，视觉与对齐完全一致。
class CanvasDotGridLayer extends StatefulWidget {
  const CanvasDotGridLayer({
    super.key,
    required this.camera,
    required this.dotColor,
    required this.devicePixelRatio,
    this.config = const DotGridLodConfig(),
    this.forceFallback = false,
  });

  final CanvasCameraNotifier camera;
  final Color dotColor;
  final double devicePixelRatio;
  final DotGridLodConfig config;
  final bool forceFallback;

  @override
  State<CanvasDotGridLayer> createState() => _CanvasDotGridLayerState();
}

class _CanvasDotGridLayerState extends State<CanvasDotGridLayer> {
  ui.FragmentShader? _shader;
  bool _shaderFailed = false;
  bool _shaderRequested = false;

  @override
  void initState() {
    super.initState();
    _ensureShader();
  }

  @override
  void didUpdateWidget(covariant CanvasDotGridLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.forceFallback && _shader == null && !_shaderFailed) {
      _ensureShader();
    }
  }

  void _ensureShader() {
    if (widget.forceFallback || _shaderFailed || _shader != null) return;
    final ready = DotGridShaderProgramCache.readyProgram;
    if (ready != null) {
      _shader = _instantiate(ready);
      return;
    }
    // 测试绑定环境下默认使用零分配 drawRawPoints 路径，避免挂起异步资产加载
    if (WidgetsBinding.instance is! WidgetsFlutterBinding) {
      return;
    }
    if (_shaderRequested) return;
    _shaderRequested = true;
    unawaited(_loadAsync());
  }

  ui.FragmentShader? _instantiate(ui.FragmentProgram program) {
    try {
      return program.fragmentShader();
    } on Object catch (error) {
      _shaderFailed = true;
      debugPrint('ExMind dot grid shader fallback: $error');
      return null;
    }
  }

  Future<void> _loadAsync() async {
    try {
      final program = await DotGridShaderProgramCache.load();
      if (!mounted || widget.forceFallback) return;
      final created = _instantiate(program);
      if (created != null && mounted) {
        setState(() => _shader = created);
      }
    } on Object catch (error) {
      _shaderFailed = true;
      debugPrint('ExMind dot grid shader fallback: $error');
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        painter: CanvasGridPainter(
          camera: widget.camera,
          dotColor: widget.dotColor,
          devicePixelRatio: widget.devicePixelRatio,
          config: widget.config,
          shader: widget.forceFallback ? null : _shader,
        ),
      ),
    );
  }
}

/// 随画布平移与缩放连续自适应的 Zoom-Adaptive LOD 点阵网格绘制器：
/// - 支持 GLSL FragmentShader 单次全屏绘制与零堆分配 `drawRawPoints` 回退双路径；
/// - 彻底移除旧版每帧 `toImageSync` 纹理重建与静态固定步长截断。
class CanvasGridPainter extends CustomPainter {
  CanvasGridPainter({
    required this.camera,
    required this.dotColor,
    required this.devicePixelRatio,
    this.config = const DotGridLodConfig(),
    this.shader,
  }) : super(repaint: camera);

  final CanvasCameraNotifier camera;
  final Color dotColor;
  final double devicePixelRatio;
  final DotGridLodConfig config;
  final ui.FragmentShader? shader;

  // 复用型浮点坐标缓冲（仅在视口扩大时扩容，缩放/平移稳态下零 GC 分配）。
  static Float32List _fineScratch = Float32List(2048);
  static Float32List _midScratch = Float32List(1024);
  static Float32List _majorScratch = Float32List(512);

  static Float32List _ensureCapacity(Float32List current, int neededFloats) {
    if (current.length >= neededFloats) return current;
    var cap = current.length;
    while (cap < neededFloats) {
      cap *= 2;
    }
    return Float32List(cap);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || dotColor.a <= 0.0005) return;
    final scale = camera.scale;
    if (!scale.isFinite || scale <= 0) return;

    final lod = DotGridLod.compute(scale, config: config);
    final origin = lod.wrappedMajorOrigin(camera.pan);

    final effect = shader;
    if (effect != null) {
      _paintWithShader(canvas, size, lod, origin, effect);
      return;
    }
    _paintWithRawPoints(canvas, size, lod, origin);
  }

  void _paintWithShader(
    Canvas canvas,
    Size size,
    DotGridLod lod,
    Offset origin,
    ui.FragmentShader effect,
  ) {
    final safeDpr = devicePixelRatio.clamp(1.0, 4.0);
    final aa = 0.72 / safeDpr;
    effect
      // uOrigin (vec2)
      ..setFloat(0, origin.dx)
      ..setFloat(1, origin.dy)
      // uFineStep (float)
      ..setFloat(2, lod.fineScreenStep)
      // uColor (vec4)
      ..setFloat(3, dotColor.r)
      ..setFloat(4, dotColor.g)
      ..setFloat(5, dotColor.b)
      ..setFloat(6, dotColor.a)
      // uRadii (vec3)
      ..setFloat(7, lod.fineRadius)
      ..setFloat(8, lod.midRadius)
      ..setFloat(9, lod.majorRadius)
      // uAlphas (vec3)
      ..setFloat(10, lod.fineAlpha)
      ..setFloat(11, lod.midAlpha)
      ..setFloat(12, lod.majorAlpha)
      // uAA (float)
      ..setFloat(13, aa);

    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = effect,
    );
  }

  void _paintWithRawPoints(
    Canvas canvas,
    Size size,
    DotGridLod lod,
    Offset origin,
  ) {
    final step = lod.fineScreenStep;
    final margin = lod.majorRadius + 2.0;
    final minIx = ((-origin.dx - margin) / step).floor();
    final maxIx = ((size.width - origin.dx + margin) / step).ceil();
    final minIy = ((-origin.dy - margin) / step).floor();
    final maxIy = ((size.height - origin.dy + margin) / step).ceil();

    final cols = maxIx - minIx + 1;
    final rows = maxIy - minIy + 1;
    if (cols <= 0 || rows <= 0) return;

    final drawFine = lod.fineAlpha > 0.004;
    final totalCells = cols * rows;
    if (drawFine) {
      _fineScratch = _ensureCapacity(_fineScratch, totalCells * 2);
    }
    final maxMidPoints = ((cols + 1) >> 1) * ((rows + 1) >> 1) + cols + rows + 4;
    _midScratch = _ensureCapacity(_midScratch, maxMidPoints * 2);
    final maxMajorPoints =
        ((cols + 3) >> 2) * ((rows + 3) >> 2) + cols + rows + 4;
    _majorScratch = _ensureCapacity(_majorScratch, maxMajorPoints * 2);

    var fineLen = 0;
    var midLen = 0;
    var majorLen = 0;

    for (var iy = minIy; iy <= maxIy; iy++) {
      final y = origin.dy + iy * step;
      final iyEven = (iy & 1) == 0;
      final iyQuad = (iy & 3) == 0;

      if (iyQuad) {
        for (var ix = minIx; ix <= maxIx; ix++) {
          final x = origin.dx + ix * step;
          if ((ix & 3) == 0) {
            _majorScratch[majorLen++] = x;
            _majorScratch[majorLen++] = y;
          } else if ((ix & 1) == 0) {
            _midScratch[midLen++] = x;
            _midScratch[midLen++] = y;
          } else if (drawFine) {
            _fineScratch[fineLen++] = x;
            _fineScratch[fineLen++] = y;
          }
        }
      } else if (iyEven) {
        for (var ix = minIx; ix <= maxIx; ix++) {
          final x = origin.dx + ix * step;
          if ((ix & 1) == 0) {
            _midScratch[midLen++] = x;
            _midScratch[midLen++] = y;
          } else if (drawFine) {
            _fineScratch[fineLen++] = x;
            _fineScratch[fineLen++] = y;
          }
        }
      } else if (drawFine) {
        for (var ix = minIx; ix <= maxIx; ix++) {
          _fineScratch[fineLen++] = origin.dx + ix * step;
          _fineScratch[fineLen++] = y;
        }
      }
    }

    final baseAlpha = dotColor.a;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    if (drawFine && fineLen > 0) {
      paint
        ..color = dotColor.withValues(alpha: baseAlpha * lod.fineAlpha)
        ..strokeWidth = lod.fineRadius * 2.0;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_fineScratch, 0, fineLen),
        paint,
      );
    }

    if (midLen > 0) {
      paint
        ..color = dotColor.withValues(alpha: baseAlpha * lod.midAlpha)
        ..strokeWidth = lod.midRadius * 2.0;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_midScratch, 0, midLen),
        paint,
      );
    }

    if (majorLen > 0) {
      paint
        ..color = dotColor.withValues(alpha: baseAlpha * lod.majorAlpha)
        ..strokeWidth = lod.majorRadius * 2.0;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.sublistView(_majorScratch, 0, majorLen),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CanvasGridPainter oldDelegate) {
    return oldDelegate.camera != camera ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.config != config ||
        oldDelegate.shader != shader ||
        (oldDelegate.devicePixelRatio - devicePixelRatio).abs() > 0.01;
  }
}
