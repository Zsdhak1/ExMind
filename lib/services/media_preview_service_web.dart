import 'dart:js_interop';
import 'dart:typed_data';

import 'attachment_service.dart';
import 'media_preview_service.dart';
import 'thumbnail_service.dart';
import 'web_file_picker_helper.dart';

MediaPreviewService createPlatformMediaPreviewService() =>
    WebMediaPreviewService();

/// Web 端媒体与文档预览实现：
/// - 支持通过浏览器原生 `<input type="file" accept="image/*" multiple>` 选取图片并异步生成紧凑缩略图；
/// - 本地磁盘直读保持降级提示，画布节点优先直接复用已缓存/内嵌缩略图。
class WebMediaPreviewService implements MediaPreviewService {
  final BoundedLruCache<String, FilePreviewResult> _bytesPreviewCache =
      BoundedLruCache<String, FilePreviewResult>(maxEntries: 24);

  @override
  bool get supportsLocalMedia => false;

  @override
  void clearMemoryCache() {
    _bytesPreviewCache.clear();
    ThumbnailService.instance.clearCache();
  }

  String _bytesKey(String cacheKey, int page, int targetWidth) =>
      'bytes|$cacheKey|$page|$targetWidth';

  @override
  FilePreviewResult? getCachedBytesPreviewSync({
    required String cacheKey,
    int page = 1,
    int targetWidth = 520,
  }) {
    if (cacheKey.trim().isEmpty) return null;
    return _bytesPreviewCache.get(_bytesKey(cacheKey, page, targetWidth));
  }

  @override
  Future<FilePreviewResult> loadFilePreviewFromBytes({
    required String cacheKey,
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    int page = 1,
    int targetWidth = 520,
  }) async {
    final fullKey = _bytesKey(cacheKey, page, targetWidth);
    final cached = _bytesPreviewCache.get(fullKey);
    if (cached != null) return cached;
    final res = previewFileBytesCommon(
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      page: page,
    );
    if (res.status != FilePreviewStatus.error) {
      _bytesPreviewCache.put(fullKey, res);
    }
    return res;
  }

  @override
  Future<List<PickedImageFile>> pickImageFiles() async {
    final files = await pickBrowserFiles(accept: 'image/*', multiple: true);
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
    bool allowOfficeAutomation = true,
  }) async {
    return const FilePreviewResult(
      status: FilePreviewStatus.unsupported,
      message: '网页端暂不支持直接读取本地磁盘预览，请使用桌面端查看或点击备用链接',
    );
  }
}
