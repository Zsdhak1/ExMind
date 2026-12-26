import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Qt dimensions, spacing, radii, layers and icons', () {
    expect(
      [for (final d in AetherDensity.values) AetherMetrics(d)].map(
        (m) => [
          m.controlHeight,
          m.smallControlHeight,
          m.touchTargetMin,
          m.rowHeight,
          m.menuItemHeight,
          m.menuPaddingH,
          m.toolbarHeight,
          m.railCollapsedWidth,
          m.railExpandedWidth,
          m.formPaddingH,
          m.iconSizeButton,
          m.iconSizeNav,
        ],
      ),
      [
        [28, 24, 28, 28, 26, 10, 40, 52, 208, 8, 16, 18],
        [34, 28, 34, 36, 32, 12, 48, 60, 240, 12, 18, 20],
        [44, 36, 44, 48, 42, 16, 56, 72, 264, 16, 20, 24],
      ],
    );
    const s = AetherShapeTokens();
    expect(
      [
        s.none,
        s.xs,
        s.sm,
        s.md,
        s.lg,
        s.lgIncreased,
        s.xl,
        s.full,
        s.focusRingWidth,
        s.focusRingGap,
      ],
      [0, 4, 8, 12, 16, 20, 28, 9999, 2, 2],
    );
    expect(AetherSpacing.scale, [2, 4, 6, 8, 12, 16, 20, 24, 32]);
    expect(AetherOverlayLayer.values.map((e) => e.z), [
      100,
      200,
      300,
      400,
      500,
      600,
      700,
    ]);
    expect(AetherIcons.values.length, 193);
    for (final icon in AetherIcons.values) {
      expect(icon.filled.codePoint, icon.outline.codePoint);
      expect(icon.filled.fontFamily, isNot(icon.outline.fontFamily));
    }
    const added = {
      AetherIcons.formatAlignLeft: 0xe236,
      AetherIcons.formatAlignCenter: 0xe234,
      AetherIcons.formatAlignRight: 0xe237,
      AetherIcons.formatBold: 0xe238,
      AetherIcons.formatItalic: 0xe23f,
      AetherIcons.formatStrikethrough: 0xe246,
      AetherIcons.formatUnderlined: 0xe249,
      AetherIcons.accountTree: 0xe97a,
      AetherIcons.subdirectoryArrowRight: 0xe5da,
      AetherIcons.stickyNote2: 0xf1fc,
      AetherIcons.centerFocusStrong: 0xe3b4,
      AetherIcons.fitScreen: 0xea10,
      AetherIcons.openWith: 0xe89f,
      AetherIcons.addBox: 0xe146,
      AetherIcons.unfoldMore: 0xe5d7,
      AetherIcons.unfoldLess: 0xe5d6,
      AetherIcons.image: 0xe3f4,
      AetherIcons.linkOff: 0xe16f,
      AetherIcons.alignHorizontalLeft: 0xe00d,
      AetherIcons.alignHorizontalCenter: 0xe00f,
      AetherIcons.alignHorizontalRight: 0xe010,
      AetherIcons.alignVerticalTop: 0xe00c,
      AetherIcons.alignVerticalCenter: 0xe011,
      AetherIcons.alignVerticalBottom: 0xe015,
      AetherIcons.horizontalDistribute: 0xe014,
      AetherIcons.verticalDistribute: 0xe076,
      AetherIcons.workspacePremium: 0xe7af,
      AetherIcons.lightbulb: 0xe90f,
      AetherIcons.cloudSync: 0xeb5a,
      AetherIcons.importExport: 0xe8d5,
      AetherIcons.selectAll: 0xe162,
      AetherIcons.dashboardCustomize: 0xe99b,
      AetherIcons.send: 0xe163,
      AetherIcons.chatBubble: 0xe0cb,
      AetherIcons.smartToy: 0xf06c,
      AetherIcons.formatPaint: 0xe243,
      AetherIcons.restoreFromTrash: 0xe938,
      AetherIcons.deleteForever: 0xe92b,
      AetherIcons.login: 0xea77,
      AetherIcons.myLocation: 0xe55c,
      AetherIcons.monitoring: 0xf190,
      AetherIcons.densityMedium: 0xeb9e,
      AetherIcons.findReplace: 0xe881,
    };
    for (final MapEntry(:key, :value) in added.entries) {
      expect(key.outline.codePoint, value);
      expect(key.filled.codePoint, value);
    }
  });
  test('fractional DPI and responsive breakpoints', () {
    for (final d in [1.0, 1.25, 1.5, 2.0, 3.0]) {
      final layout = AetherLayoutMetrics(
        width: 599.99,
        dpr: d,
        safeAreaBottom: 24,
        keyboardHeight: 210,
      );
      expect(layout.hairline * d, d.round());
      expect(layout.physicalHairline * d, 1);
      expect(layout.bottomInset, 210);
    }
    for (final (i, w) in [599.99, 600.0, 840.0, 1200.0, 1600.0].indexed) {
      final l = AetherLayoutMetrics(width: w);
      expect(l.sizeClass.index, i);
      expect(l.columns, [4, 8, 12, 12, 12][i]);
      expect(l.contentColumns, [1, 2, 2, 3, 4][i]);
      expect(l.pageMargin, [16, 24, 24, 24, 24][i]);
      expect(l.gutter, [8, 16, 16, 24, 24][i]);
      expect(
        l.maxContentWidth,
        [double.infinity, double.infinity, 960, 1080, 1160][i],
      );
    }
  });
  test('all normal and emphasized type roles', () {
    const t = AetherTypography(TargetPlatform.windows);
    for (final (i, r) in AetherTypeRole.values.indexed) {
      final s = t.style(r);
      expect(
        s.fontSize,
        [48, 40, 32, 28, 24, 20, 19, 16, 14, 15, 14, 12, 13.5, 12, 11, 12.5][i],
      );
      expect(
        s.height! * s.fontSize!,
        closeTo(
          [56, 48, 40, 36, 32, 28, 26, 22, 20, 22, 20, 18, 20, 16, 16, 20][i],
          1e-10,
        ),
      );
      expect(
        s.letterSpacing,
        [-.6, -.4, -.25, -.2, -.1, 0, 0, .1, 0, 0, 0, 0, .1, .25, .35, 0][i],
      );
      expect(
        s.fontWeight,
        [7, 8, 12, 13, 14].contains(i) ? FontWeight.w500 : FontWeight.w400,
      );
      expect(
        t.style(r, emphasized: true).fontWeight,
        i < 9 || i == 12 ? FontWeight.w600 : FontWeight.w500,
      );
    }
    expect(
      AetherTypography.tabular(t.monoBody).fontFeatures!.single.feature,
      'tnum',
    );
  });
  test('platform font fallbacks avoid Roboto on Linux', () {
    const linux = AetherTypography(TargetPlatform.linux);
    final regular = linux.style(AetherTypeRole.bodyMedium);
    expect(regular.fontFamily, 'Noto Sans CJK SC');
    expect(regular.fontFamilyFallback, ['Ubuntu', 'DejaVu Sans', 'sans-serif']);
    expect([
      regular.fontFamily,
      ...?regular.fontFamilyFallback,
    ], isNot(contains('Roboto')));
    final mono = linux.monoBody;
    expect(mono.fontFamily, 'DejaVu Sans Mono');
    expect(mono.fontFamilyFallback, [
      'Noto Sans Mono',
      'monospace',
      'Noto Sans CJK SC',
    ]);
    expect([
      mono.fontFamily,
      ...?mono.fontFamilyFallback,
    ], isNot(anyOf(contains('Roboto'), contains('Cascadia Mono'))));
    const windows = AetherTypography(TargetPlatform.windows);
    expect(
      windows.style(AetherTypeRole.bodyMedium).fontFamily,
      'Segoe UI Variable Text',
    );
    expect(windows.monoBody.fontFamily, 'Cascadia Mono');
    const android = AetherTypography(TargetPlatform.android);
    expect(android.style(AetherTypeRole.bodyMedium).fontFamily, 'Roboto');
    expect(android.monoBody.fontFamily, 'monospace');
  });
  test('dual shadow snapshots', () {
    for (final b in Brightness.values) {
      final e = AetherElevationTokens(b);
      expect(e.shadows(0), isEmpty);
      for (var i = 0; i < 4; i++) {
        final s = e.shadows(i + 1);
        expect(s.first.blurRadius, [8, 14, 22, 36][i]);
        expect(s.first.offset.dy, [2, 4, 7, 14][i]);
        expect(s.last.blurRadius, [3, 5, 7, 10][i]);
        expect(s.last.offset.dy, 1);
        expect(
          s.first.color.a,
          (b == Brightness.dark
              ? [.24, .30, .38, .48]
              : [.09, .13, .17, .24])[i],
        );
        expect(
          s.last.color.a,
          (b == Brightness.dark
              ? [.12, .14, .16, .20]
              : [.05, .06, .07, .09])[i],
        );
      }
      expect(e.shadows(-2), isEmpty);
      expect(e.shadows(99), e.shadows(4));
    }
  });
}
