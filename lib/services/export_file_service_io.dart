import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'export_file_service.dart';

final ExportFileService exportFileService = _IoExportFileService();

class _IoExportFileService implements ExportFileService {
  @override
  bool get supportsLocalDialogs => Platform.isWindows;

  String _sanitizeName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|\r\n]'), '_').trim();
    return cleaned.isEmpty ? 'ExMind导出' : cleaned;
  }

  String _escapePs(String value) => value.replaceAll("'", "''");

  Future<String?> _runSaveDialog({
    required String suggestedFileName,
    required String filterLabel,
    required String extension,
  }) async {
    if (!Platform.isWindows) return null;
    final safeName = _sanitizeName(suggestedFileName);
    final ext = extension.replaceFirst(RegExp(r'^\.'), '');
    final filter = '${_escapePs(filterLabel)} (*.$ext)|*.$ext|所有文件 (*.*)|*.*';
    final script = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
\$dlg = New-Object System.Windows.Forms.SaveFileDialog
\$dlg.Title = '导出导图文件'
\$dlg.FileName = '${_escapePs(safeName)}'
\$dlg.DefaultExt = '$ext'
\$dlg.Filter = '$filter'
if (\$dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output \$dlg.FileName
}
''';
    final res = await Process.run(
      'powershell',
      <String>['-NoProfile', '-STA', '-Command', script],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (res.exitCode != 0) return null;
    final path = (res.stdout as String).trim();
    return path.isEmpty ? null : path;
  }

  @override
  Future<String?> saveTextFile({
    required String suggestedFileName,
    required String content,
    required String filterLabel,
    required String extension,
  }) async {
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
      final script = '''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
\$img = [System.Drawing.Image]::FromFile('${_escapePs(tmp.path)}')
try {
  [System.Windows.Forms.Clipboard]::SetImage(\$img)
} finally {
  \$img.Dispose()
}
''';
      final res = await Process.run(
        'powershell',
        <String>['-NoProfile', '-STA', '-Command', script],
      );
      return res.exitCode == 0;
    } finally {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
  }

  @override
  Future<PickedImportFile?> pickImportFile() async {
    if (!Platform.isWindows) return null;
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.OpenFileDialog
$dlg.Title = '导入思维导图 (.xmind / .md / .json)'
$dlg.Filter = '支持的导图格式 (*.xmind;*.md;*.markdown;*.json)|*.xmind;*.md;*.markdown;*.json|XMind 文件 (*.xmind)|*.xmind|Markdown 文档 (*.md;*.markdown)|*.md;*.markdown|ExMind JSON (*.json)|*.json'
if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output $dlg.FileName
}
''';
    final res = await Process.run(
      'powershell',
      <String>['-NoProfile', '-STA', '-Command', script],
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
    final name = norm.contains('/') ? norm.substring(norm.lastIndexOf('/') + 1) : norm;
    return PickedImportFile(name: name, bytes: bytes, path: path);
  }
}
