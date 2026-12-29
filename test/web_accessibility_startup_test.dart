import 'dart:io';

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
}
