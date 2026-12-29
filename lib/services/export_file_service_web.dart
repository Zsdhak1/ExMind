import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'export_file_service.dart';

final ExportFileService exportFileService = _WebExportFileService();

class _WebExportFileService implements ExportFileService {
  @override
  bool get supportsLocalDialogs => false;

  String _ensureExtension(String suggestedFileName, String extension) {
    final cleaned = suggestedFileName
        .replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_')
        .trim();
    final base = cleaned.isEmpty ? 'ExMind导出' : cleaned;
    final ext = extension.replaceFirst(RegExp(r'^\.'), '').trim();
    if (ext.isEmpty) return base;
    return base.toLowerCase().endsWith('.${ext.toLowerCase()}')
        ? base
        : '$base.$ext';
  }

  String _inferMime(String extension) {
    final ext = extension.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    return switch (ext) {
      'svg' => 'image/svg+xml;charset=utf-8',
      'pdf' => 'application/pdf',
      'md' || 'markdown' => 'text/markdown;charset=utf-8',
      'json' => 'application/json;charset=utf-8',
      'png' => 'image/png',
      'xmind' || 'zip' => 'application/zip',
      _ => 'application/octet-stream',
    };
  }

  String? _triggerDownload(
    String suggestedFileName,
    Uint8List bytes,
    String extension,
  ) {
    try {
      final fileName = _ensureExtension(suggestedFileName, extension);
      final blob = web.Blob(
        <JSAny>[bytes.toJS].toJS,
        web.BlobPropertyBag(type: _inferMime(extension)),
      );
      final url = web.URL.createObjectURL(blob);
      final anchor =
          web.document.createElement('a') as web.HTMLAnchorElement;
      anchor.href = url;
      anchor.download = fileName;
      anchor.style.display = 'none';
      web.document.body?.appendChild(anchor);
      anchor.click();
      anchor.remove();
      Future<void>.delayed(const Duration(seconds: 10), () {
        web.URL.revokeObjectURL(url);
      });
      return fileName;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> saveTextFile({
    required String suggestedFileName,
    required String content,
    required String filterLabel,
    required String extension,
  }) async {
    return _triggerDownload(
      suggestedFileName,
      Uint8List.fromList(utf8.encode(content)),
      extension,
    );
  }

  @override
  Future<String?> saveBinaryFile({
    required String suggestedFileName,
    required Uint8List bytes,
    required String filterLabel,
    required String extension,
  }) async {
    return _triggerDownload(suggestedFileName, bytes, extension);
  }

  @override
  Future<bool> copyPngToClipboard(Uint8List pngBytes) async => false;

  @override
  Future<PickedImportFile?> pickImportFile() async => null;

  @override
  Future<PickedImportFile?> pickBackupZipFile() async => null;
}
