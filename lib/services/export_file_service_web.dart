import 'dart:typed_data';

import 'export_file_service.dart';

final ExportFileService exportFileService = _WebExportFileService();

class _WebExportFileService implements ExportFileService {
  @override
  bool get supportsLocalDialogs => false;

  @override
  Future<String?> saveTextFile({
    required String suggestedFileName,
    required String content,
    required String filterLabel,
    required String extension,
  }) async =>
      null;

  @override
  Future<String?> saveBinaryFile({
    required String suggestedFileName,
    required Uint8List bytes,
    required String filterLabel,
    required String extension,
  }) async =>
      null;

  @override
  Future<bool> copyPngToClipboard(Uint8List pngBytes) async => false;

  @override
  Future<PickedImportFile?> pickImportFile() async => null;

  @override
  Future<PickedImportFile?> pickBackupZipFile() async => null;
}
