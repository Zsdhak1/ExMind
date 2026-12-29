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

  /// Windows 默认程序打开文件/链接的 PowerShell 命令（通过环境变量传递目标避免命令注入）。
  static const String windowsOpenCommand =
      r'Start-Process -FilePath $env:EXMIND_TARGET';

  /// 生成 Windows 资源管理器定位命令（通过环境变量传递目标路径并给 `/select,` 目标加引号以兼容含逗号路径）。
  static String buildWindowsRevealScript({required bool isFile}) {
    if (isFile) {
      return r'''Start-Process -FilePath explorer.exe -ArgumentList ('/select,"' + $env:EXMIND_TARGET + '"')''';
    }
    return r'''Start-Process -FilePath explorer.exe -ArgumentList ('"' + $env:EXMIND_TARGET + '"')''';
  }

  static AttachmentActionResult? _validateWindowsRevealPath(String path) {
    if (path.contains('"')) {
      return const AttachmentActionResult.fail('出于安全策略，已阻止包含引号字符的路径');
    }
    return null;
  }

  static ({String? canonicalPath, bool isFile, String? error})
      _resolveCanonicalExistingPath(String localPath) {
    final isFile = File(localPath).existsSync();
    final isDir = !isFile && Directory(localPath).existsSync();
    if (!isFile && !isDir) {
      return (canonicalPath: null, isFile: false, error: null);
    }
    try {
      final resolved = isFile
          ? File(localPath).resolveSymbolicLinksSync()
          : Directory(localPath).resolveSymbolicLinksSync();
      return (canonicalPath: resolved, isFile: isFile, error: null);
    } catch (e) {
      return (canonicalPath: null, isFile: isFile, error: '$e');
    }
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
      final resolved = _resolveCanonicalExistingPath(localPath);
      if (resolved.error != null) {
        return AttachmentActionResult.fail('无法解析目标路径：${resolved.error}');
      }
      final canonicalPath = resolved.canonicalPath;
      if (canonicalPath == null) {
        return AttachmentActionResult.fail('找不到本地文件：$localPath（可能已被移动或删除）');
      }
      final canonicalValidation =
          FilePathSecurity.validateLocalPathForOpen(canonicalPath);
      if (!canonicalValidation.isAllowed) {
        return AttachmentActionResult.fail(
          canonicalValidation.reason ?? '出于安全策略，已阻止打开该目标路径',
        );
      }
      try {
        if (Platform.isAndroid) {
          final mime = attachment.mimeType?.trim() ?? '';
          final ok = await AndroidPlatformBridge.openLocalFile(
            path: canonicalPath,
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
              windowsOpenCommand,
            ],
            environment: <String, String>{'EXMIND_TARGET': canonicalPath},
          );
          if (res.exitCode != 0) {
            return AttachmentActionResult.fail('打开文件失败：${res.stderr}');
          }
          return AttachmentActionResult.ok('已打开 ${attachment.name}');
        } else if (Platform.isMacOS) {
          await Process.run('open', <String>[canonicalPath]);
          return AttachmentActionResult.ok('已打开 ${attachment.name}');
        } else {
          await Process.run('xdg-open', <String>[canonicalPath]);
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
              windowsOpenCommand,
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
    final resolved = _resolveCanonicalExistingPath(trimmed);
    if (resolved.error != null) {
      return AttachmentActionResult.fail('无法解析目标路径：${resolved.error}');
    }
    final canonicalPath = resolved.canonicalPath;
    if (canonicalPath == null) {
      return AttachmentActionResult.fail('路径不存在：$trimmed');
    }
    final canonicalValidation =
        FilePathSecurity.validateLocalPathForRead(canonicalPath);
    if (!canonicalValidation.isAllowed) {
      return AttachmentActionResult.fail(
        canonicalValidation.reason ?? '出于安全策略，已阻止定位该目标路径',
      );
    }
    try {
      if (Platform.isWindows) {
        final quoteErr = _validateWindowsRevealPath(canonicalPath);
        if (quoteErr != null) return quoteErr;
        if (canonicalPath.contains(',') || !resolved.isFile) {
          final res = await Process.run(
            'powershell',
            <String>[
              '-NoProfile',
              '-NonInteractive',
              '-Command',
              buildWindowsRevealScript(isFile: resolved.isFile),
            ],
            environment: <String, String>{'EXMIND_TARGET': canonicalPath},
          );
          if (res.exitCode != 0) {
            return AttachmentActionResult.fail('打开文件夹失败：${res.stderr}');
          }
        } else {
          await Process.run(
            'explorer.exe',
            <String>['/select,$canonicalPath'],
          );
        }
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
