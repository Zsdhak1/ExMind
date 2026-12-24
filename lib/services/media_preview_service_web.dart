import 'media_preview_service.dart';

MediaPreviewService createPlatformMediaPreviewService() =>
    WebMediaPreviewService();

/// Web 端媒体与文档预览降级实现。
class WebMediaPreviewService implements MediaPreviewService {
  @override
  bool get supportsLocalMedia => false;

  @override
  void clearMemoryCache() {}

  @override
  Future<List<PickedImageFile>> pickImageFiles() async =>
      const <PickedImageFile>[];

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
}
