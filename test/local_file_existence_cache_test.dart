import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/local_image_provider.dart';
import 'package:exmind/canvas/rich_node_body.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final Uint8List _kValidPng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

Widget _wrapTestWidget(Widget child) {
  return MaterialApp(
    home: AetherTheme(
      data: AetherThemeData(
        seedColor: const Color(0xFF3B6EF5),
        brightness: Brightness.light,
      ),
      child: AetherOverlayHost(
        child: Scaffold(
          body: Center(
            child: SizedBox(width: 280, height: 220, child: child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  tearDown(() {
    resetLocalFileExistsCacheForTesting();
  });

  group('Async file existence cache unit tests', () {
    test('concurrent lookups for the same normalized path trigger one probe', () async {
      var probeCount = 0;
      final completer = Completer<bool>();
      resetLocalFileExistsCacheForTesting(
        probeOverride: (path) {
          probeCount++;
          return completer.future;
        },
      );

      final listenable = watchLocalFileExists('  /tmp/exmind_dedup.png  ');
      expect(listenable.value, isNull);

      final f1 = localFileExistsAsync('/tmp/exmind_dedup.png');
      final f2 = localFileExistsAsync(' /tmp/exmind_dedup.png ');
      final f3 = localFileExistsAsync('/tmp/exmind_dedup.png');

      expect(probeCount, 1);

      completer.complete(true);
      final results = await Future.wait<bool>([f1, f2, f3]);
      expect(results, <bool>[true, true, true]);
      expect(probeCount, 1);
      expect(localFileExistsCached('/tmp/exmind_dedup.png'), isTrue);
      expect(listenable.value, isTrue);

      // Subsequent cached lookup must not trigger another probe.
      expect(await localFileExistsAsync('/tmp/exmind_dedup.png'), isTrue);
      expect(probeCount, 1);
    });

    test('blocked UNC, device, NUL-byte, and empty paths return false without touching disk', () async {
      var probeCount = 0;
      resetLocalFileExistsCacheForTesting(
        probeOverride: (path) async {
          probeCount++;
          return true;
        },
      );

      const blockedPaths = <String?>[
        null,
        '',
        '   ',
        r'\\server\share\image.png',
        '//server/share/image.png',
        r'\/server/share/image.png',
        r'/\server\share\image.png',
        r'\\?\C:\Windows\System32\calc.exe',
        r'\\.\COM1',
        '/tmp/evil\x00.png',
      ];

      for (final p in blockedPaths) {
        expect(localFileExistsCached(p), isFalse, reason: 'cached for $p');
        expect(watchLocalFileExists(p).value, isFalse, reason: 'watch for $p');
        expect(await localFileExistsAsync(p), isFalse, reason: 'async for $p');
      }
      expect(probeCount, 0);
    });

    test('LRU cap bounds memory and evicts least-recently-used entries', () async {
      var probeCount = 0;
      resetLocalFileExistsCacheForTesting(
        maxEntries: 3,
        probeOverride: (path) async {
          probeCount++;
          return true;
        },
      );

      await localFileExistsAsync('/a');
      await localFileExistsAsync('/b');
      await localFileExistsAsync('/c');
      expect(probeCount, 3);

      // Touch /a so /b becomes the oldest entry.
      expect(localFileExistsCached('/a'), isTrue);

      // Adding /d evicts /b.
      await localFileExistsAsync('/d');
      expect(localFileExistsCached('/b'), isNull);
      expect(localFileExistsCached('/a'), isTrue);
      expect(localFileExistsCached('/c'), isTrue);
      expect(localFileExistsCached('/d'), isTrue);
    });

    test('staleness TTL expiry refreshes in background and notifies listeners', () async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      var diskExists = true;
      var probeCount = 0;

      resetLocalFileExistsCacheForTesting(
        clockOverride: () => now,
        ttl: const Duration(seconds: 10),
        probeOverride: (path) async {
          probeCount++;
          return diskExists;
        },
      );

      final listenable = watchLocalFileExists('/tmp/ttl_test.png');
      final observed = <bool?>[];
      void listener() => observed.add(listenable.value);
      listenable.addListener(listener);
      addTearDown(() => listenable.removeListener(listener));

      await Future<void>.delayed(Duration.zero);
      expect(listenable.value, isTrue);
      expect(probeCount, 1);

      // Within TTL: no new probe.
      now = now.add(const Duration(seconds: 5));
      expect(localFileExistsCached('/tmp/ttl_test.png'), isTrue);
      expect(probeCount, 1);

      // Past TTL: returns last known value non-blockingly and refreshes asynchronously.
      diskExists = false;
      now = now.add(const Duration(seconds: 10));
      expect(localFileExistsCached('/tmp/ttl_test.png'), isTrue);
      await Future<void>.delayed(Duration.zero);

      expect(probeCount, 2);
      expect(listenable.value, isFalse);
      expect(observed, <bool?>[true, false]);
    });

    test('invalidation discards stale in-flight probes and re-probes active listeners', () async {
      final firstProbe = Completer<bool>();
      var callIndex = 0;
      resetLocalFileExistsCacheForTesting(
        probeOverride: (path) {
          callIndex++;
          if (callIndex == 1) {
            return firstProbe.future;
          }
          return Future<bool>.value(true);
        },
      );

      final listenable = watchLocalFileExists('/tmp/race.png');
      void noop() {}
      listenable.addListener(noop);
      addTearDown(() => listenable.removeListener(noop));

      expect(callIndex, 1);

      // Invalidate while probe #1 is still in flight -> starts probe #2.
      invalidateLocalFileExists('/tmp/race.png');
      await Future<void>.delayed(Duration.zero);
      expect(callIndex, 2);
      expect(listenable.value, isTrue);

      // Now complete stale probe #1 with false -> must NOT overwrite cache or notifier.
      firstProbe.complete(false);
      await Future<void>.delayed(Duration.zero);
      expect(localFileExistsCached('/tmp/race.png'), isTrue);
      expect(listenable.value, isTrue);

      // Global invalidation also re-probes active listeners.
      invalidateAllLocalFileExists();
      await Future<void>.delayed(Duration.zero);
      expect(callIndex, 3);
    });
  });

  group('Reactive missing-file widget tests', () {
    testWidgets('ImageNodeBody avoids probing flash and updates on create, delete, and relocate', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('exmind_img_cache_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final imgFile = File('${tempDir.path}${Platform.pathSeparator}photo.png');
      final relocatedFile = File(
        '${tempDir.path}${Platform.pathSeparator}relocated.png',
      );
      relocatedFile.writeAsBytesSync(_kValidPng1x1);

      // Use a controlled probe first to verify zero missing-file flash while probing.
      final probeGate = Completer<bool>();
      resetLocalFileExistsCacheForTesting(
        probeOverride: (_) => probeGate.future,
      );

      MindNode buildNode(String path) => MindNode(
        id: 'img_1',
        parentId: 'root',
        title: 'photo.png',
        kind: NodeKind.image,
        payload: NodePayload(
          imageLocalPath: path,
          imageNaturalWidth: 100,
          imageNaturalHeight: 100,
          displayWidth: 240,
        ),
      );

      await tester.pumpWidget(
        _wrapTestWidget(
          ImageNodeBody(
            node: buildNode(imgFile.path),
            accentColor: const Color(0xFF3B82F6),
            textColor: const Color(0xFF111827),
            isInverted: false,
            onToggleContentCollapsed: () {},
            onOpenLightbox: () {},
            onRelocateMedia: () {},
          ),
        ),
      );

      // While probing, must NOT flash missing media message.
      expect(find.text('图片已移动或不存在'), findsNothing);

      // Resolve probe as missing -> shows missing fallback box.
      probeGate.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('图片已移动或不存在'), findsOneWidget);

      // Switch to real filesystem probing, create file on disk, and invalidate.
      resetLocalFileExistsCacheForTesting();
      await tester.pumpWidget(
        _wrapTestWidget(
          ImageNodeBody(
            node: buildNode(imgFile.path),
            accentColor: const Color(0xFF3B82F6),
            textColor: const Color(0xFF111827),
            isInverted: false,
            onToggleContentCollapsed: () {},
            onOpenLightbox: () {},
            onRelocateMedia: () {},
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('图片已移动或不存在'), findsOneWidget);

      // Create the file and invalidate -> Image appears, missing box disappears.
      imgFile.writeAsBytesSync(_kValidPng1x1);
      invalidateLocalFileExists(imgFile.path);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('图片已移动或不存在'), findsNothing);
      expect(find.byType(Image), findsOneWidget);

      // Delete the file and invalidate -> missing box reappears.
      imgFile.deleteSync();
      invalidateLocalFileExists(imgFile.path);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('图片已移动或不存在'), findsOneWidget);

      // Relocate node to relocatedFile -> Image appears.
      invalidateLocalFileExists(imgFile.path);
      invalidateLocalFileExists(relocatedFile.path);
      await tester.pumpWidget(
        _wrapTestWidget(
          ImageNodeBody(
            node: buildNode(relocatedFile.path),
            accentColor: const Color(0xFF3B82F6),
            textColor: const Color(0xFF111827),
            isInverted: false,
            onToggleContentCollapsed: () {},
            onOpenLightbox: () {},
            onRelocateMedia: () {},
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('图片已移动或不存在'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('FileNodeBody badge card avoids probing flash and updates on create/delete', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('exmind_file_cache_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final docFile = File('${tempDir.path}${Platform.pathSeparator}report.pdf');
      final probeGate = Completer<bool>();
      resetLocalFileExistsCacheForTesting(
        probeOverride: (_) => probeGate.future,
      );

      final fileNode = MindNode(
        id: 'file_1',
        parentId: 'root',
        title: 'report.pdf',
        kind: NodeKind.file,
        payload: NodePayload(
          fileRef: AttachmentRef(
            id: 'att_1',
            name: 'report.pdf',
            localPath: docFile.path,
            mimeType: 'application/pdf',
          ),
          fileDisplayMode: FileNodeDisplayMode.badgeCard,
          fileSizeBytes: 2048,
        ),
      );

      Widget buildWidget() => _wrapTestWidget(
        FileNodeBody(
          node: fileNode,
          accentColor: const Color(0xFF3B82F6),
          textColor: const Color(0xFF111827),
          isInverted: false,
          onToggleContentCollapsed: () {},
          onToggleDisplayMode: (_) {},
          onChangePage: (_, {pageCount, aspectRatio}) {},
          onOpenFile: () {},
          onOpenLightbox: () {},
          onRelocateMedia: () {},
        ),
      );

      await tester.pumpWidget(buildWidget());

      // While probing, shows standard metadata row without flashing '文件已移动'.
      expect(find.text('文件已移动'), findsNothing);
      expect(find.textContaining('PDF'), findsWidgets);

      // Probe returns false -> shows '文件已移动'.
      probeGate.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('文件已移动'), findsOneWidget);

      // Switch to real filesystem probing.
      resetLocalFileExistsCacheForTesting();
      await tester.pumpWidget(buildWidget());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('文件已移动'), findsOneWidget);

      // Create file on disk and invalidate -> '文件已移动' disappears.
      docFile.writeAsStringSync('%PDF-1.4\n');
      invalidateLocalFileExists(docFile.path);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('文件已移动'), findsNothing);
      expect(find.textContaining('2.0 KB'), findsOneWidget);

      // Delete file and invalidate -> '文件已移动' returns.
      docFile.deleteSync();
      invalidateLocalFileExists(docFile.path);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('文件已移动'), findsOneWidget);
    });
  });

  group('Static regression guard', () {
    test('build and media paths contain zero synchronous disk existence checks', () {
      const guardedFiles = <String>[
        'lib/canvas/rich_node_body.dart',
        'lib/canvas/local_image_provider_io.dart',
        'lib/ui/floating_pdf_pip_window.dart',
        'lib/ui/workbench_page_media_io.dart',
      ];

      for (final relPath in guardedFiles) {
        final content = File(relPath).readAsStringSync();
        expect(
          content.contains('existsSync'),
          isFalse,
          reason: '$relPath must not call existsSync()',
        );
        expect(
          content.contains('localFileExistsSync'),
          isFalse,
          reason: '$relPath must not call localFileExistsSync()',
        );
      }

      final webContent =
          File('lib/canvas/local_image_provider_web.dart').readAsStringSync();
      expect(
        webContent.contains('dart:io'),
        isFalse,
        reason: 'local_image_provider_web.dart must remain free of dart:io',
      );
    });
  });
}
