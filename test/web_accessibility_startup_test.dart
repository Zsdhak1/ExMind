import 'dart:io';

import 'package:exmind/main.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Web host accessibility configuration (web/index.html)', () {
    late String indexHtml;

    setUpAll(() {
      final file = File('web/index.html');
      expect(file.existsSync(), isTrue, reason: 'web/index.html must exist');
      indexHtml = file.readAsStringSync();
    });

    test('viewport meta tag permits user scaling and omits zoom locks', () {
      final viewportMatch = RegExp(
        r'<meta\s+name="viewport"\s+content="([^"]+)"\s*/?>',
        caseSensitive: false,
      ).firstMatch(indexHtml);

      expect(
        viewportMatch,
        isNotNull,
        reason: 'web/index.html should define a viewport meta tag',
      );

      final content = viewportMatch!.group(1)!;
      expect(content, contains('width=device-width'));
      expect(content, contains('initial-scale=1.0'));
      expect(content, contains('viewport-fit=cover'));
      expect(content, isNot(contains('user-scalable=no')));
      expect(content, isNot(contains('maximum-scale=1.0')));
    });

    test('root html, body stylesheet allows manipulation instead of touch-action: none', () {
      final rootRuleMatch = RegExp(
        r'html\s*,\s*body\s*\{([^}]*)\}',
        dotAll: true,
      ).firstMatch(indexHtml);

      expect(
        rootRuleMatch,
        isNotNull,
        reason: 'web/index.html should define an html, body CSS rule',
      );

      final declarations = rootRuleMatch!.group(1)!;
      expect(declarations, contains('touch-action: manipulation;'));
      expect(declarations, isNot(contains('touch-action: none')));
    });
  });

  group('Web startup semantics initialization (lib/main.dart)', () {
    testWidgets(
      'enables SemanticsBinding and disables browser context menu on web startup',
      semanticsEnabled: false,
      (tester) async {
        var contextMenuDisabled = false;
        expect(SemanticsBinding.instance.semanticsEnabled, isFalse);

        final handle = initializePlatformStartup(
          isWeb: true,
          disableContextMenu: () async {
            contextMenuDisabled = true;
          },
        );
        try {
          expect(contextMenuDisabled, isTrue);
          expect(handle, isNotNull);
          expect(SemanticsBinding.instance.semanticsEnabled, isTrue);
        } finally {
          handle?.dispose();
        }
        expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
      },
    );

    testWidgets(
      'does not eagerly enable SemanticsBinding on non-web desktop startup',
      semanticsEnabled: false,
      (tester) async {
        expect(SemanticsBinding.instance.semanticsEnabled, isFalse);

        final handle = initializePlatformStartup(
          isWeb: false,
          targetPlatform: TargetPlatform.windows,
        );
        addTearDown(() => handle?.dispose());

        expect(handle, isNull);
        expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
      },
    );
  });
}
