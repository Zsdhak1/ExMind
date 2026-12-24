import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'attachment_service.dart';
import 'media_preview_service.dart';
import 'thumbnail_service.dart';

MediaPreviewService createPlatformMediaPreviewService() =>
    WebMediaPreviewService();

/// Web 端媒体与文档预览实现：
/// - 支持通过浏览器原生 `<input type="file" accept="image/*" multiple>` 选取图片并异步生成紧凑缩略图；
/// - 本地磁盘直读保持降级提示，画布节点优先直接复用已缓存/内嵌缩略图。
class WebMediaPreviewService implements MediaPreviewService {
  @override
  bool get supportsLocalMedia => false;

  @override
  void clearMemoryCache() {
    ThumbnailService.instance.clearCache();
  }

  @override
  Future<List<PickedImageFile>> pickImageFiles() async {
    final files = await _pickBrowserFiles(accept: 'image/*', multiple: true);
    if (files.isEmpty) return const <PickedImageFile>[];

    final out = <PickedImageFile>[];
    for (final file in files) {
      final name = file.name.trim().isEmpty ? '图片' : file.name.trim();
      final mime = file.type.trim().isNotEmpty
          ? file.type.trim()
          : inferMimeFromName(name);
      final size = file.size;

      // 大于 40 MB 的超大原图跳过全量缓冲读取，防止阻塞浏览器内存
      if (size <= 0 || size > ThumbnailService.maxSourceBytes) {
        out.add(
          PickedImageFile(
            name: name,
            sizeBytes: size > 0 ? size : null,
          ),
        );
        continue;
      }

      try {
        final buffer = await file.arrayBuffer().toDart;
        final bytes = buffer.toDart.asUint8List();
        final dims = probeImageHeaderBytes(bytes);
        final sourceKey = 'web_img|$name|$size|${file.lastModified}';
        final thumb =
            await ThumbnailService.instance.generateImageThumbnailFromBytes(
          bytes,
          sourceKey: sourceKey,
          mimeType: mime,
        );
        out.add(
          PickedImageFile(
            name: name,
            naturalWidth: dims?.width ?? thumb?.width,
            naturalHeight: dims?.height ?? thumb?.height,
            sizeBytes: size,
            thumbnailBase64: thumb?.base64Data,
            thumbnailMime: thumb?.mimeType,
            thumbnailWidth: thumb?.width,
            thumbnailHeight: thumb?.height,
            thumbnailSourceKey: thumb?.sourceKey,
          ),
        );
      } catch (_) {
        out.add(
          PickedImageFile(
            name: name,
            sizeBytes: size,
          ),
        );
      }
    }
    return out;
  }

  @override
  Future<PickedImageFile?> readClipboardImageToFile(String projectId) async =>
      null;

  @override
  Future<LocalFileStatInfo> statLocalFile(String localPath) async =>
      const LocalFileStatInfo(exists: false);

  @override
  Future<({double width, double height})?> probeImageFileDimensions(
    String localPath,
  ) async =>
      null;

  @override
  FilePreviewResult? getCachedPreviewSync({
    required String? localPath,
    int page = 1,
    int targetWidth = 520,
  }) =>
      null;

  @override
  Future<FilePreviewResult> loadFilePreview({
    required String? localPath,
    required String fileName,
    String? mimeType,
    int page = 1,
    int targetWidth = 520,
  }) async {
    return const FilePreviewResult(
      status: FilePreviewStatus.unsupported,
      message: '网页端暂不支持直接读取本地磁盘预览，请使用桌面端查看或点击备用链接',
    );
  }

  Future<List<web.File>> _pickBrowserFiles({
    required String accept,
    required bool multiple,
  }) {
    final completer = Completer<List<web.File>>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = accept
      ..multiple = multiple;
    input.style.display = 'none';
    web.document.body?.append(input);

    var finished = false;
    Timer? focusFallbackTimer;
    late final JSFunction onChange;
    late final JSFunction onCancel;
    late final JSFunction onWindowFocus;

    void finish(List<web.File> result) {
      if (finished) return;
      finished = true;
      focusFallbackTimer?.cancel();
      input.removeEventListener('change', onChange);
      input.removeEventListener('cancel', onCancel);
      web.window.removeEventListener('focus', onWindowFocus);
      input.remove();
      if (!completer.isCompleted) completer.complete(result);
    }

    List<web.File> readInputFiles() {
      final list = input.files;
      if (list == null || list.length == 0) return const <web.File>[];
      final res = <web.File>[];
      for (var i = 0; i < list.length; i++) {
        final f = list.item(i);
        if (f != null) res.add(f);
      }
      return res;
    }

    onChange = ((web.Event _) {
      finish(readInputFiles());
    }).toJS;

    onCancel = ((web.Event _) {
      finish(const <web.File>[]);
    }).toJS;

    onWindowFocus = ((web.Event _) {
      focusFallbackTimer?.cancel();
      focusFallbackTimer = Timer(const Duration(milliseconds: 650), () {
        finish(readInputFiles());
      });
    }).toJS;

    input.addEventListener('change', onChange);
    input.addEventListener('cancel', onCancel);
    web.window.addEventListener('focus', onWindowFocus);
    input.click();

    return completer.future;
  }
}
