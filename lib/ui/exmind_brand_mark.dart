import 'package:material_ui/material_ui.dart';

/// ExMind 官方矢量品牌标识（精确还原 ExMind-D8-Tide 平行 S 型潮汐丝带与负空间穿插）。
///
/// 小尺寸（`<= 26`）自动切换为 3 股光学优化版本（`ExMind-D8-Tide-small`），
/// 大尺寸采用完整 4 股版本（`ExMind-D8-Tide`），在任意 DPI 下保持矢量锐度。
class ExMindBrandMark extends StatelessWidget {
  const ExMindBrandMark({
    super.key,
    this.size = 22,
  });

  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ExMindTideLogoPainter(compact: size <= 26),
        ),
      ),
    );
  }
}

class _ExMindTideLogoPainter extends CustomPainter {
  const _ExMindTideLogoPainter({required this.compact});

  final bool compact;

  static const List<List<Color>> _backStopsFull = <List<Color>>[
    <Color>[
      Color(0xFFFF7F4A),
      Color(0xFFE23C66),
      Color(0xFF611C5B),
      Color(0xFF4731B9),
      Color(0xFF5F78FF),
    ],
    <Color>[
      Color(0xFFFD5759),
      Color(0xFFC62B70),
      Color(0xFF511553),
      Color(0xFF4632CE),
      Color(0xFF6963FC),
    ],
    <Color>[
      Color(0xFFE13482),
      Color(0xFFA51E83),
      Color(0xFF421268),
      Color(0xFF5125BA),
      Color(0xFF8056F9),
    ],
    <Color>[
      Color(0xFFAF2BAD),
      Color(0xFF731A80),
      Color(0xFF300F64),
      Color(0xFF712DC4),
      Color(0xFFB365FB),
    ],
  ];

  static const List<List<Color>> _frontStopsFull = <List<Color>>[
    <Color>[
      Color(0xFF6237E8),
      Color(0xFFC625AE),
      Color(0xFFFF5044),
      Color(0xFFFF7216),
      Color(0xFFFF8837),
    ],
    <Color>[
      Color(0xFF9B31D3),
      Color(0xFFEC3084),
      Color(0xFFFF6026),
      Color(0xFFFF9D21),
      Color(0xFFFFB234),
    ],
    <Color>[
      Color(0xFFD9339C),
      Color(0xFFFC424E),
      Color(0xFFFF8823),
      Color(0xFFFFB930),
      Color(0xFFFFD568),
    ],
    <Color>[
      Color(0xFFF44476),
      Color(0xFFFF6047),
      Color(0xFFFFAC37),
      Color(0xFFFFD86C),
      Color(0xFFFFE18B),
    ],
  ];

  static const List<double> _gradientPositions = <double>[
    0.0,
    0.25,
    0.5,
    0.75,
    1.0,
  ];

  Path _ribbonPath(double y1, double y2) {
    return Path()
      ..moveTo(4, y1)
      ..lineTo(20, y1)
      ..cubicTo(52, y1, 48, y2, 80, y2)
      ..lineTo(96, y2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide / 100.0;
    final double dx = (size.width - size.shortestSide) * 0.5;
    final double dy = (size.height - size.shortestSide) * 0.5;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(s, s);

    final List<(double, double, int)> strands = compact
        ? const <(double, double, int)>[
            (11, 65, 0),
            (23, 77, 1),
            (35, 89, 3),
          ]
        : const <(double, double, int)>[
            (11, 62, 0),
            (20, 71, 1),
            (29, 80, 2),
            (38, 89, 3),
          ];
    final double strokeWidth = compact ? 8.16 : 6.12;
    final double gapWidth = compact ? 39.16 : 40.12;
    final double gapY1 = compact ? 77.0 : 75.5;
    final double gapY2 = compact ? 23.0 : 24.5;

    // 1) 后股丝带 + 负空间穿插切割（BlendMode.clear 在独立图层中精确镂空）
    const Rect layerBounds = Rect.fromLTWH(0, 0, 100, 100);
    canvas.saveLayer(layerBounds, Paint());
    for (final (double y1, double y2, int stopIdx) in strands) {
      final Paint paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt
        ..isAntiAlias = true
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _backStopsFull[stopIdx],
          stops: _gradientPositions,
        ).createShader(const Rect.fromLTRB(14, 14, 86, 86));
      canvas.drawPath(_ribbonPath(y1, y2), paint);
    }
    final Paint cutPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = gapWidth
      ..strokeCap = StrokeCap.butt
      ..blendMode = BlendMode.clear
      ..isAntiAlias = true;
    canvas.drawPath(_ribbonPath(gapY1, gapY2), cutPaint);
    canvas.restore();

    // 2) 前股丝带（垂直翻转：左下电光紫蓝 -> 右上晨光浅金）
    canvas.save();
    canvas.translate(0, 100);
    canvas.scale(1, -1);
    for (final (double y1, double y2, int stopIdx) in strands) {
      final Paint paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt
        ..isAntiAlias = true
        ..shader = LinearGradient(
          begin: const Alignment(-0.86, -0.24),
          end: const Alignment(0.86, 0.24),
          colors: _frontStopsFull[stopIdx],
          stops: _gradientPositions,
        ).createShader(const Rect.fromLTRB(7, 38, 93, 62));
      canvas.drawPath(_ribbonPath(y1, y2), paint);
    }
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ExMindTideLogoPainter oldDelegate) =>
      oldDelegate.compact != compact;
}
