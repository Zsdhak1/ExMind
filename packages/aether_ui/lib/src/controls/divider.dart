part of 'controls.dart';

enum AetherDividerAlignment { start, center, end }

class AetherDivider extends StatelessWidget {
  const AetherDivider({
    super.key,
    this.axis = Axis.horizontal,
    this.physicalHairline = false,
    this.insetStart = 0,
    this.insetEnd = 0,
    this.label,
    this.labelAlignment = AetherDividerAlignment.center,
    this.strong = false,
    this.tone = AetherTone.neutral,
    this.thickness,
  });
  final Axis axis;
  final bool physicalHairline, strong;
  final double insetStart, insetEnd;
  final double? thickness;
  final String? label;
  final AetherDividerAlignment labelAlignment;
  final AetherTone tone;
  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context),
        layout = AetherTheme.layoutOf(context),
        reduceMotion = AetherTheme.motionOf(context).reduceMotion;
    final h = axis == Axis.horizontal;
    final color = tone == AetherTone.neutral
        ? (strong ? c.outline : c.outlineVariant)
        : tone.resolve(c).base;
    final width =
        thickness ??
        (physicalHairline ? layout.physicalHairline : layout.hairline);
    return AetherAnimatedColor(
      color: color,
      duration: const Duration(milliseconds: 150),
      reduceMotion: reduceMotion,
      builder: (context, animatedColor, _) => LayoutBuilder(
        builder: (context, constraints) {
          final span = h
              ? (constraints.hasBoundedWidth ? constraints.maxWidth : 120.0)
              : (constraints.hasBoundedHeight ? constraints.maxHeight : 24.0);
          final line = Expanded(
            child: Container(
              height: h ? width : null,
              width: h ? null : width,
              color: animatedColor,
            ),
          );
          return SizedBox(
            width: h ? span : null,
            height: h ? null : span,
            child: Padding(
              padding: h
                  ? EdgeInsetsDirectional.only(start: insetStart, end: insetEnd)
                  : EdgeInsets.only(top: insetStart, bottom: insetEnd),
              child: Flex(
                direction: axis,
                spacing: 10,
                children: [
                  if (label == null ||
                      labelAlignment != AetherDividerAlignment.start)
                    line,
                  if (label != null)
                    RotatedBox(
                      quarterTurns: h ? 0 : 1,
                      child: AetherText(
                        label!,
                        role: AetherTypeRole.labelSmall,
                        color: tone == AetherTone.neutral
                            ? c.onSurfaceVariant
                            : animatedColor,
                      ),
                    ),
                  if (label != null &&
                      labelAlignment != AetherDividerAlignment.end)
                    line,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
