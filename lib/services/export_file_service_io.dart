import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'android_platform_bridge.dart';
import 'export_file_service.dart';

final ExportFileService exportFileService = _IoExportFileService();

class _IoExportFileService implements ExportFileService {
  @override
  bool get supportsLocalDialogs => Platform.isWindows || Platform.isAndroid;

  String _sanitizeName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_').trim();
    return cleaned.isEmpty ? 'ExMind导出' : cleaned;
  }

  Future<String?> _runSaveDialog({
    required String suggestedFileName,
    required String filterLabel,
    required String extension,
  }) async {
    if (!Platform.isWindows) return null;
    final safeName = _sanitizeName(suggestedFileName);
    final ext = extension.replaceFirst(RegExp(r'^\.'), '');
    final filter = '$filterLabel (*.$ext)|*.$ext|所有文件 (*.*)|*.*';
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.SaveFileDialog
$dlg.Title = '导出导图文件'
$dlg.FileName = $env:EXMIND_DLG_NAME
$dlg.DefaultExt = $env:EXMIND_DLG_EXT
$dlg.Filter = $env:EXMIND_DLG_FILTER
if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output $dlg.FileName
}
''';
    final res = await Process.run(
      'powershell',
      const <String>['-NoProfile', '-STA', '-Command', script],
      environment: <String, String>{
        'EXMIND_DLG_NAME': safeName,
        'EXMIND_DLG_EXT': ext,
        'EXMIND_DLG_FILTER': filter,
      },
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) return null;
    final path = (res.stdout as String).trim();
    return path.isEmpty ? null : path;
  }

  String _inferExportMime(String extension) {
    final ext = extension.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    return switch (ext) {
      'zip' => 'application/zip',
      'json' => 'application/json',
      'md' || 'markdown' => 'text/markdown',
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'svg' => 'image/svg+xml',
      'pdf' => 'application/pdf',
      'xmind' => 'application/octet-stream',
      _ => 'application/octet-stream',
    };
  }

  Future<String?> _saveViaAndroidSaf({
    required String suggestedFileName,
    required String extension,
    required Uint8List bytes,
  }) async {
    final safeName = _sanitizeName(suggestedFileName);
    final ext = extension.replaceFirst(RegExp(r'^\.'), '');
    final fileName = safeName.toLowerCase().endsWith('.$ext')
        ? safeName
        : '$safeName.$ext';
    final tmp = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}exmind_exp_${DateTime.now().microsecondsSinceEpoch}_$fileName',
    );
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      return await AndroidPlatformBridge.saveFile(
        suggestedName: fileName,
        mimeType: _inferExportMime(ext),
        sourcePath: tmp.path,
      );
    } finally {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  @override
  Future<String?> saveTextFile({
    required String suggestedFileName,
    required String content,
    required String filterLabel,
    required String extension,
  }) async {
    if (Platform.isAndroid) {
      return _saveViaAndroidSaf(
        suggestedFileName: suggestedFileName,
        extension: extension,
        bytes: Uint8List.fromList(utf8.encode(content)),
      );
    }
    final path = await _runSaveDialog(
      suggestedFileName: suggestedFileName,
      filterLabel: filterLabel,
      extension: extension,
    );
    if (path == null) return null;
    await File(path).writeAsString(content, encoding: utf8);
    return path;
  }

  @override
  Future<String?> saveBinaryFile({
    required String suggestedFileName,
    required Uint8List bytes,
    required String filterLabel,
    required String extension,
  }) async {
    if (Platform.isAndroid) {
      return _saveViaAndroidSaf(
        suggestedFileName: suggestedFileName,
        extension: extension,
        bytes: bytes,
      );
    }
    final path = await _runSaveDialog(
      suggestedFileName: suggestedFileName,
      filterLabel: filterLabel,
      extension: extension,
    );
    if (path == null) return null;
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  @override
  Future<bool> copyPngToClipboard(Uint8List pngBytes) async {
    if (!Platform.isWindows || pngBytes.isEmpty) return false;
    final tmp = File(
      '${Directory.systemTemp.path}\\exmind_clip_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    try {
      await tmp.writeAsBytes(pngBytes, flush: true);
      const script = r'''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$img = [System.Drawing.Image]::FromFile($env:EXMIND_CLIP_PATH)
try {
  [System.Windows.Forms.Clipboard]::SetImage($img)
} finally {
  $img.Dispose()
}
''';
      final res = await Process.run(
        'powershell',
        const <String>['-NoProfile', '-STA', '-Command', script],
        environment: <String, String>{'EXMIND_CLIP_PATH': tmp.path},
      );
      return res.exitCode == 0;
    } finally {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  @override
  Future<PickedImportFile?> pickImportFile() => _pickFile(backup: false);

  @override
  Future<PickedImportFile?> pickBackupZipFile() => _pickFile(backup: true);

  Future<PickedImportFile?> _pickFile({required bool backup}) async {
    if (Platform.isAndroid) {
      final picked = await AndroidPlatformBridge.pickFiles(
        mimeTypes: backup ? const ['application/zip', '*/*'] : const ['*/*'],
        allowMultiple: false,
        targetSubdir: 'imports',
      );
      if (picked.isEmpty) return null;
      final item = picked.first;
      final file = File(item.path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return PickedImportFile(name: item.name, bytes: bytes, path: item.path);
    }
    if (!Platform.isWindows) return null;
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.OpenFileDialog
if ($env:EXMIND_PICK_BACKUP -eq '1') {
  $dlg.Title = '恢复整库备份'
  $dlg.Filter = '整库备份 (*.zip)|*.zip'
} else {
$dlg.Title = '导入思维导图 (.xmind / .md / .json)'
$dlg.Filter = '支持的导图格式 (*.xmind;*.md;*.markdown;*.json)|*.xmind;*.md;*.markdown;*.json|兼容导图文件 (*.xmind)|*.xmind|Markdown 文档 (*.md;*.markdown)|*.md;*.markdown|ExMind JSON (*.json)|*.json'
}
if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output $dlg.FileName
}
''';
    final res = await Process.run(
      'powershell',
      <String>['-NoProfile', '-STA', '-Command', script],
      environment: {'EXMIND_PICK_BACKUP': backup ? '1' : '0'},
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) return null;
    final path = (res.stdout as String).trim();
    if (path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final norm = path.replaceAll('\\', '/');
    final name = norm.contains('/')
        ? norm.substring(norm.lastIndexOf('/') + 1)
        : norm;
    return PickedImportFile(name: name, bytes: bytes, path: path);
  }
}
