import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:exmind/models/node_payload.dart';
import 'package:exmind/services/thumbnail_service.dart';
import 'package:exmind/services/web_update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 生成一张带高熵彩色纹理的大分辨率 PNG（用于验证缩略图真实压缩显著减体积）。
Future<Uint8List> _createLargeSamplePng(int width, int height) async {
  final rgba = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      rgba[i] = ((x * 37 + y * 13) ^ (x * y)) & 0xFF;
      rgba[i + 1] = ((x * 19 + y * 53) ^ (x + y * 3)) & 0xFF;
      rgba[i + 2] = ((x * 7 + y * 97) ^ (y >> 1)) & 0xFF;
      rgba[i + 3] = 255;
    }
  }
  final descriptor = ui.ImageDescriptor.raw(
    await ui.ImmutableBuffer.fromUint8List(rgba),
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await descriptor.instantiateCodec();
  final frame = await codec.getNextFrame();
  final byteData =
      await frame.image.toByteData(format: ui.ImageByteFormat.png);
  frame.image.dispose();
  codec.dispose();
  descriptor.dispose();
  return byteData!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ThumbnailService Pipeline', () {
    setUp(() {
      ThumbnailService.instance.clearCache();
    });

    test('NodePayload thumbnail fields round-trip JSON and stay backward compatible',
        () {
      final legacy = NodePayload.fromJson(const <String, dynamic>{
        'imageWebUrl': 'https://example.com/a.png',
      });
      expect(legacy.hasThumbnail, isFalse);
      expect(legacy.thumbnailBase64, isNull);

      final withThumb = NodePayload(
        imageWebUrl: 'https://example.com/a.png',
        thumbnailBase64: base64Encode(<int>[1, 2, 3, 4]),
        thumbnailMime: 'image/webp',
        thumbnailWidth: 320,
        thumbnailHeight: 180,
        thumbnailSourceKey: 'img_key_1',
      );
      final decoded = NodePayload.fromJson(withThumb.toJson());
      expect(decoded.hasThumbnail, isTrue);
      expect(decoded.thumbnailMime, 'image/webp');
      expect(decoded.thumbnailWidth, 320);
      expect(decoded.thumbnailHeight, 180);
      expect(decoded.thumbnailSourceKey, 'img_key_1');
      expect(decoded.effectiveImageAspectRatio, closeTo(320 / 180, 0.01));
    });

    test('generates compact thumbnail significantly smaller than original and reuses cache',
        () async {
      final largePng = await _createLargeSamplePng(960, 640);
      expect(largePng.length, greaterThan(120 * 1024));

      final svc = ThumbnailService.instance;
      final beforeGen = svc.generationCount;
      final beforeHits = svc.cacheHits;

      final first = await svc.generateImageThumbnailFromBytes(
        largePng,
        sourceKey: 'sample_large_960x640',
        mimeType: 'image/png',
        maxDimension: 240,
      );
      expect(first, isNotNull);
      expect(first!.width, lessThanOrEqualTo(240));
      expect(first.height, lessThanOrEqualTo(240));
      // Thumbnail size must be significantly smaller than original (> 50% reduction)
      expect(first.bytes.length, lessThan(largePng.length ~/ 2));
      expect(svc.generationCount, beforeGen + 1);

      // Repeat call hits memory cache without regenerating
      final second = await svc.generateImageThumbnailFromBytes(
        largePng,
        sourceKey: 'sample_large_960x640',
        mimeType: 'image/png',
        maxDimension: 240,
      );
      expect(second, isNotNull);
      expect(identical(first.bytes, second!.bytes), isTrue);
      expect(svc.generationCount, beforeGen + 1);
      expect(svc.cacheHits, greaterThan(beforeHits));

      // Payload sync resolution also caches decoded bytes for instant repeated renders
      final payload = NodePayload(
        thumbnailBase64: first.base64Data,
        thumbnailMime: first.mimeType,
        thumbnailWidth: first.width,
        thumbnailHeight: first.height,
        thumbnailSourceKey: 'payload_cached_key',
      );
      final p1 = svc.resolveFromPayloadSync(payload);
      final hitsAfterFirstPayload = svc.cacheHits;
      final p2 = svc.resolveFromPayloadSync(payload);
      expect(p1, isNotNull);
      expect(p2, isNotNull);
      expect(identical(p1!.memoryImage, p2!.memoryImage), isTrue);
      expect(svc.cacheHits, greaterThan(hitsAfterFirstPayload));
    });

    test('deduplicates concurrent generation requests for the same sourceKey',
        () async {
      final largePng = await _createLargeSamplePng(640, 480);
      final svc = ThumbnailService.instance;
      final beforeGen = svc.generationCount;

      final results = await Future.wait<CachedThumbnail?>([
        svc.generateImageThumbnailFromBytes(
          largePng,
          sourceKey: 'concurrent_key',
          maxDimension: 240,
        ),
        svc.generateImageThumbnailFromBytes(
          largePng,
          sourceKey: 'concurrent_key',
          maxDimension: 240,
        ),
        svc.generateImageThumbnailFromBytes(
          largePng,
          sourceKey: 'concurrent_key',
          maxDimension: 240,
        ),
      ]);

      expect(results.every((r) => r != null), isTrue);
      expect(svc.generationCount, beforeGen + 1);
    });
  });

  group('WebUpdateService Auto-Update', () {
    test('detects newer buildId non-intrusively and flushes save before reload',
        () async {
      var remoteBuildId = '20261224-100000-aaaa111';
      var fetchCount = 0;
      var backgroundPrepCalled = false;
      var reloadCalled = false;
      final callOrder = <String>[];

      final client = MockClient((req) async {
        fetchCount++;
        expect(req.url.path, '/version.json');
        expect(req.url.queryParameters.containsKey('_t'), isTrue);
        return http.Response(
          jsonEncode(<String, dynamic>{
            'version': '1.0.0',
            'build_id': remoteBuildId,
            'built_at': '2026-12-24T15:00:00Z',
            'notes': '新版本已就绪',
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final service = WebUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.0.0',
          buildId: '20261224-100000-aaaa111',
          builtAt: '2026-12-24T10:00:00Z',
        ),
        httpClient: client,
        manifestUri: Uri.parse('https://exmind.hljup.cn/version.json'),
        resumeThrottle: const Duration(seconds: 60),
        enabled: true,
        onPrepareBackgroundUpdate: () async {
          backgroundPrepCalled = true;
        },
        onApplyReload: () async {
          reloadCalled = true;
          callOrder.add('reload');
        },
      );
      addTearDown(service.dispose);

      // 1. Same build -> no update
      expect(await service.checkForUpdate(), isFalse);
      expect(service.hasUpdate, isFalse);
      expect(reloadCalled, isFalse);

      // 2. Throttled resume check skips duplicate fetch
      expect(await service.checkForUpdate(respectThrottle: true), isFalse);
      expect(fetchCount, 1);

      // 3. New version published on server -> discovered without interrupting user
      remoteBuildId = '20261224-150000-bbbb222';
      expect(await service.checkForUpdate(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(service.hasUpdate, isTrue);
      expect(service.availableUpdate?.buildId, '20261224-150000-bbbb222');
      expect(backgroundPrepCalled, isTrue);
      expect(reloadCalled, isFalse); // Never auto-reloads mid-edit!

      // 4. User confirms update -> flushes unsaved work BEFORE reload
      await service.applyUpdate(
        beforeReload: () async {
          callOrder.add('flushSave');
        },
      );
      expect(reloadCalled, isTrue);
      expect(callOrder, <String>['flushSave', 'reload']);
    });
  });
}
