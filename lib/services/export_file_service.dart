import 'dart:typed_data';

import 'export_file_service_web.dart'
    if (dart.library.io) 'export_file_service_io.dart' as impl;

class PickedImportFile {
  const PickedImportFile({
    required this.name,
    required this.bytes,
    this.path,
  });

  final String name;
  final Uint8List bytes;
  final String? path;
}

/// 跨平台导图导入/导出与剪贴板图片复制服务。
abstract class ExportFileService {
  static ExportFileService get instance => impl.exportFileService;

  bool get supportsLocalDialogs;

  Future<String?> saveTextFile({
    required String suggestedFileName,
    required String content,
    required String filterLabel,
    required String extension,
  });

  Future<String?> saveBinaryFile({
    required String suggestedFileName,
    required Uint8List bytes,
    required String filterLabel,
    required String extension,
  });

  Future<bool> copyPngToClipboard(Uint8List pngBytes);

  Future<PickedImportFile?> pickImportFile();

  Future<PickedImportFile?> pickBackupZipFile();
}
