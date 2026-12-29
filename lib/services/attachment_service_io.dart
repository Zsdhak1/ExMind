import 'dart:convert';
import 'dart:io';

import '../models/mind_node.dart';
import 'android_platform_bridge.dart';
import 'attachment_service.dart';
import 'file_path_security.dart';

AttachmentService createPlatformAttachmentService() => IoAttachmentService();

/// 桌面端附件服务（Windows 原生文件选择弹窗、默认程序直开与资源管理器定位）。
class IoAttachmentService implements AttachmentService {
  @override
  bool get supportsLocalFiles => true;

  @override
  Future<List<PickedLocalFile>> pickLocalFiles() async {
    if (Platform.isAndroid) {
      final picked = await AndroidPlatformBridge.pickFiles(
        mimeTypes: const <String>['*/*'],
        allowMultiple: true,
        targetSubdir: 'attachments',
      );
      return <PickedLocalFile>[
        for (final item in picked)
          PickedLocalFile(
            name: item.name,
            path: item.path,
            mimeType: item.mimeType.isNotEmpty
                ? item.mimeType
                : inferMimeFromName(item.name),
          ),
      ];
    }
    if (!Platform.isWindows) return const <PickedLocalFile>[];
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = '选择要挂载到节点的本地文件'
$dialog.Multiselect = $true
$dialog.Filter = '所有文件 (*.*)|*.*'
$result = $dialog.ShowDialog()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  $dialog.FileNames | ForEach-Object { Write-Output $_ }
}
''';
    try {
      final result = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-NonInteractive',
          '-STA',
          '-Command',
          script,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) return const <PickedLocalFile>[];
      final lines = LineSplitter.split(result.stdout.toString())
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      return <PickedLocalFile>[
        for (final path in lines)
          PickedLocalFile(
            name: _basename(path),
            path: path,
            mimeType: inferMimeFromName(_basename(path)),
          ),
      ];
    } catch (_) {
      return const <PickedLocalFile>[];
    }
  }

  static String encodePowerShellUtf16Base64(String script) {
    final units = script.codeUnits;
    final bytes = List<int>.filled(units.length * 2, 0);
    for (var i = 0; i < units.length; i++) {
      bytes[i * 2] = units[i] & 0xFF;
      bytes[i * 2 + 1] = (units[i] >> 8) & 0xFF;
    }
    return base64Encode(bytes);
  }

  /// 转义 PowerShell 5.1 单引号字符串中的所有单引号字符（含 Unicode 弯引号）。
  static String _escapePowerShellSingleQuoted(String value) {
    return value
        .replaceAll("'", "''")
        .replaceAll('\u2018', '\u2018\u2018')
        .replaceAll('\u2019', '\u2019\u2019')
        .replaceAll('\u201A', '\u201A\u201A')
        .replaceAll('\u201B', '\u201B\u201B');
  }

  static String buildWindowsOpenFileScript(String localPath) {
    final escaped = _escapePowerShellSingleQuoted(localPath);
    return "Start-Process -LiteralPath '$escaped'";
  }

  static String buildWindowsOpenUrlScript(Uri uri) {
    final escaped = _escapePowerShellSingleQuoted(uri.toString());
    return "Start-Process -FilePath '$escaped'";
  }

  @override
  Future<AttachmentActionResult> openAttachment(AttachmentRef attachment) async {
    final localPath = attachment.localPath?.trim();
    if (localPath != null && localPath.isNotEmpty) {
      final validation = FilePathSecurity.validateLocalPathForOpen(localPath);
      if (!validation.isAllowed) {
        return AttachmentActionResult.fail(
          validation.reason ?? '出于安全策略，已阻止打开该本地路径',
        );
      }
      final exists =
          File(localPath).existsSync() || Directory(localPath).existsSync();
      if (!exists) {
        return AttachmentActionResult.fail('找不到本地文件：$localPath（可能已被移动或删除）');
      }
      try {
        if (Platform.isAndroid) {
          final mime = attachment.mimeType?.trim() ?? '';
          final ok = await AndroidPlatformBridge.openLocalFile(
            path: localPath,
            mimeType: mime.isNotEmpty ? mime : '*/*',
          );
          return ok
              ? AttachmentActionResult.ok('已打开 ${attachment.name}')
              : const AttachmentActionResult.fail('未找到可打开该文件类型的系统应用');
        } else if (Platform.isWindows) {
          final res = await Process.run(
            'powershell',
            const <String>[
              '-NoProfile',
              '-NonInteractive',
              '-Command',
              r'Start-Process -LiteralPath $env:EXMIND_TARGET',
            ],
            environment: <String, String>{'EXMIND_TARGET': localPath},
          );
          if (res.exitCode != 0) {
            return AttachmentActionResult.fail('打开文件失败：${res.stderr}');
          }
          return AttachmentActionResult.ok('已打开 ${attachment.name}');
        } else if (Platform.isMacOS) {
          await Process.run('open', <String>[localPath]);
          return AttachmentActionResult.ok('已打开 ${attachment.name}');
        } else {
          await Process.run('xdg-open', <String>[localPath]);
          return AttachmentActionResult.ok('已打开 ${attachment.name}');
        }
      } catch (e) {
        return AttachmentActionResult.fail('打开文件失败：$e');
      }
    }

    final url = attachment.webFallbackUrl?.trim();
    if (url != null && url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        return const AttachmentActionResult.fail('链接格式无效（仅支持 http:// 或 https://）');
      }
      try {
        if (Platform.isAndroid) {
          final ok =
              await AndroidPlatformBridge.openExternalUrl(uri.toString());
          if (!ok) {
            return const AttachmentActionResult.fail('无法调起系统浏览器打开链接');
          }
        } else if (Platform.isWindows) {
          final res = await Process.run(
            'powershell',
            const <String>[
              '-NoProfile',
              '-NonInteractive',
              '-Command',
              r'Start-Process -FilePath $env:EXMIND_TARGET',
            ],
            environment: <String, String>{'EXMIND_TARGET': uri.toString()},
          );
          if (res.exitCode != 0) {
            return AttachmentActionResult.fail('打开链接失败：${res.stderr}');
          }
        } else if (Platform.isMacOS) {
          await Process.run('open', <String>[uri.toString()]);
        } else {
          await Process.run('xdg-open', <String>[uri.toString()]);
        }
        return AttachmentActionResult.ok('已在浏览器打开 ${attachment.name}');
      } catch (e) {
        return AttachmentActionResult.fail('打开链接失败：$e');
      }
    }

    return const AttachmentActionResult.fail('该附件未设置文件路径或链接');
  }

  @override
  Future<AttachmentActionResult> revealInFolder(String localPath) async {
    final trimmed = localPath.trim();
    if (trimmed.isEmpty) {
      return const AttachmentActionResult.fail('没有可定位的本地路径');
    }
    final validation = FilePathSecurity.validateLocalPathForRead(trimmed);
    if (!validation.isAllowed) {
      return AttachmentActionResult.fail(
        validation.reason ?? '出于安全策略，已阻止定位该本地路径',
      );
    }
    final isFile = File(trimmed).existsSync();
    final isDir = Directory(trimmed).existsSync();
    if (!isFile && !isDir) {
      return AttachmentActionResult.fail('路径不存在：$trimmed');
    }
    try {
      if (Platform.isWindows) {
        await Process.run(
          'explorer.exe',
          isFile ? <String>['/select,$trimmed'] : <String>[trimmed],
        );
        return const AttachmentActionResult.ok('已在资源管理器中定位');
      }
      return const AttachmentActionResult.fail('当前系统暂不支持在文件夹中定位');
    } catch (e) {
      return AttachmentActionResult.fail('打开文件夹失败：$e');
    }
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    if (idx < 0 || idx == normalized.length - 1) return path;
    return normalized.substring(idx + 1);
  }
}
