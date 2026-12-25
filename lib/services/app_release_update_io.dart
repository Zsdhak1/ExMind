import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'android_platform_bridge.dart';
import 'app_release_update_service.dart';
import 'attachment_service_io.dart';

/// Windows 原生独立更新程序（`exmind_updater.exe`）的路径定位、参数构建与残留清理工具。
///
/// 全程直接拉起纯 Win32 可执行文件，不经过 PowerShell / cmd.exe / 脚本解释器，
/// 彻底避免 PowerShell `DETACHED_PROCESS` 启动中止及安全软件（如火绒）对脚本行为的拦截。
class WindowsUpdaterLauncher {
  const WindowsUpdaterLauncher._();

  static const String updaterExeName = 'exmind_updater.exe';
  static const String updatesFolderName = 'exmind_updates';
  static const String logFileName = 'last_update.log';

  /// 持久化更新诊断日志路径：`%TEMP%\exmind_updates\last_update.log`。
  static String resolveDefaultLogPath({Directory? tempRoot}) {
    final base = tempRoot ?? Directory.systemTemp;
    final sep = Platform.pathSeparator;
    return '${base.path}$sep$updatesFolderName$sep$logFileName';
  }

  /// 优先使用更新包内自带的最新版 `exmind_updater.exe`，其次回退到当前安装目录已有副本。
  static File? resolveUpdaterExecutable({
    required Directory payloadDir,
    required Directory installDir,
  }) {
    final sep = Platform.pathSeparator;
    final fromPayload = File('${payloadDir.path}$sep$updaterExeName');
    if (fromPayload.existsSync()) return fromPayload;
    final fromInstall = File('${installDir.path}$sep$updaterExeName');
    if (fromInstall.existsSync()) return fromInstall;
    return null;
  }

  /// 构建传给 `exmind_updater.exe` 的原生命令行参数列表。
  static List<String> buildUpdaterArguments({
    required int parentPid,
    required String sourceDir,
    required String targetDir,
    required String targetExe,
    required String cleanupDir,
    required String logPath,
  }) {
    return <String>[
      '--pid',
      '$parentPid',
      '--source',
      sourceDir,
      '--target',
      targetDir,
      '--exe',
      targetExe,
      '--cleanup',
      cleanupDir,
      '--log',
      logPath,
    ];
  }

  /// 清理上次更新遗留的临时版本目录（保留 `last_update.log`）以及安装目录中的 `.old_pending` 改名文件。
  static Future<void> cleanupStaleUpdateArtifacts({
    required Directory tempUpdatesRoot,
    Directory? installDir,
    String? activeDirPath,
  }) async {
    final activeNorm = activeDirPath == null
        ? null
        : File(activeDirPath).absolute.path.toLowerCase();

    if (await tempUpdatesRoot.exists()) {
      try {
        await for (final entity in tempUpdatesRoot.list(followLinks: false)) {
          if (entity is! Directory) continue;
          final entityNorm = entity.absolute.path.toLowerCase();
          if (activeNorm != null && entityNorm == activeNorm) continue;
          try {
            await entity.delete(recursive: true);
          } catch (_) {
            // 正在被外部进程占用时静默跳过，下次启动继续清理
          }
        }
      } catch (_) {}
    }

    if (installDir != null && await installDir.exists()) {
      try {
        await for (final entity in installDir.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is File &&
              entity.path.toLowerCase().endsWith('.old_pending')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
  }
}

AppReleasePlatformDelegate createAppReleasePlatformDelegate() =>
    _IoAppReleasePlatformDelegate();

class _IoAppReleasePlatformDelegate implements AppReleasePlatformDelegate {
  _IoAppReleasePlatformDelegate() {
    if (isSupported && Platform.isWindows) {
      final updatesRoot = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}${WindowsUpdaterLauncher.updatesFolderName}',
      );
      final installDir = File(Platform.resolvedExecutable).absolute.parent;
      unawaited(
        WindowsUpdaterLauncher.cleanupStaleUpdateArtifacts(
          tempUpdatesRoot: updatesRoot,
          installDir: installDir,
        ),
      );
    }
  }
  @override
  bool get isSupported =>
      (Platform.isWindows || Platform.isAndroid) &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  bool get isWindows => Platform.isWindows;

  @override
  bool get isAndroid => Platform.isAndroid;

  @override
  String get platformLabel {
    if (Platform.isWindows) return 'Windows 桌面版';
    if (Platform.isAndroid) return 'Android 版';
    if (Platform.isMacOS) return 'macOS 桌面版';
    if (Platform.isLinux) return 'Linux 桌面版';
    return '桌面版';
  }

  @override
  Future<List<String>> detectArchitectures() async {
    if (Platform.isWindows) {
      final arch = (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '')
          .toUpperCase();
      if (arch.contains('ARM64')) {
        return const <String>['arm64', 'x64'];
      }
      return const <String>['x64'];
    }
    if (Platform.isAndroid) {
      final abis = await AndroidPlatformBridge.getSupportedAbis();
      if (abis.isNotEmpty) return abis;
      return const <String>['arm64-v8a', 'armeabi-v7a', 'x86_64'];
    }
    return const <String>['x64'];
  }

  Future<Directory> _updateCacheDir(String versionTag) async {
    final base = Platform.isAndroid
        ? await getTemporaryDirectory()
        : Directory.systemTemp;
    final safeTag = versionTag.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final dir = Directory(
      '${base.path}${Platform.pathSeparator}exmind_updates${Platform.pathSeparator}$safeTag',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<String> downloadToTempFile({
    required http.Client client,
    required Uri url,
    required String versionTag,
    required String fileName,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
  }) async {
    final dir = await _updateCacheDir(versionTag);
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final outFile = File('${dir.path}${Platform.pathSeparator}$safeName');
    final partFile = File('${outFile.path}.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final req = http.Request('GET', url);
    req.headers['User-Agent'] = 'ExMind-AutoUpdater';
    final streamed = await client.send(req).timeout(const Duration(seconds: 30));
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException('下载失败（HTTP ${streamed.statusCode}）', uri: url);
    }

    final total = streamed.contentLength ?? 0;
    var received = 0;
    final sink = partFile.openWrite();
    try {
      await for (final chunk in streamed.stream) {
        if (isCancelled()) {
          await sink.close();
          if (await partFile.exists()) await partFile.delete();
          throw StateError('cancelled');
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.flush();
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      rethrow;
    }

    if (await outFile.exists()) {
      await outFile.delete();
    }
    await partFile.rename(outFile.path);
    return outFile.path;
  }

  @override
  Future<String> computeFileSha256(String filePath) async {
    final file = File(filePath);
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  @override
  Future<({bool started, String message})> installDownloadedPackage({
    required String packagePath,
    required String versionTag,
  }) async {
    if (Platform.isAndroid) {
      final res = await AndroidPlatformBridge.installApk(packagePath);
      return (
        started: res.launched,
        message: res.message ??
            (res.launched ? '已调起系统安装器，请按提示完成升级' : '调起系统安装器失败'),
      );
    }

    if (Platform.isWindows) {
      return _installWindowsUpdate(
        packagePath: packagePath,
        versionTag: versionTag,
      );
    }

    return (started: false, message: '当前平台暂不支持自动安装，请前往 GitHub 手动下载');
  }

  Future<({bool started, String message})> _installWindowsUpdate({
    required String packagePath,
    required String versionTag,
  }) async {
    final lower = packagePath.toLowerCase();
    // 1. 如果是 .exe 安装程序，直接独立拉起并退出当前进程
    if (lower.endsWith('.exe')) {
      await Process.start(
        packagePath,
        const <String>[],
        mode: ProcessStartMode.detached,
      );
      Timer(const Duration(milliseconds: 250), () => exit(0));
      return (started: true, message: '已启动安装程序，正在退出旧版本...');
    }

    // 2. 如果是便携更新 .zip，先在临时目录安全解包并校验 exmind.exe
    if (!lower.endsWith('.zip')) {
      return (started: false, message: '不支持的更新包格式：$packagePath');
    }

    final pkgFile = File(packagePath);
    if (!await pkgFile.exists()) {
      return (started: false, message: '找不到已下载的更新包');
    }

    final parentDir = pkgFile.parent;
    final stageDir =
        Directory('${parentDir.path}${Platform.pathSeparator}staged');
    if (await stageDir.exists()) {
      await stageDir.delete(recursive: true);
    }
    await stageDir.create(recursive: true);

    final bytes = await pkgFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final stageCanon = stageDir.absolute.path;
    for (final entry in archive.files) {
      final rel = entry.name.replaceAll('\\', '/');
      if (rel.isEmpty || rel.startsWith('/') || rel.contains('..')) continue;
      final outPath =
          '$stageCanon${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}';
      if (entry.isFile) {
        final outFile = File(outPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(entry.content as List<int>, flush: true);
      } else {
        await Directory(outPath).create(recursive: true);
      }
    }

    // 自动识别顶层是否存在单层包装目录（如 ExMind-v1.1.0-windows-x64/exmind.exe）
    var payloadDir = stageDir;
    final directExe =
        File('${stageDir.path}${Platform.pathSeparator}exmind.exe');
    if (!await directExe.exists()) {
      final children = await stageDir.list().toList();
      final subDirs = children.whereType<Directory>().toList();
      if (subDirs.length == 1 &&
          await File('${subDirs.first.path}${Platform.pathSeparator}exmind.exe')
              .exists()) {
        payloadDir = subDirs.first;
      }
    }

    if (!await File('${payloadDir.path}${Platform.pathSeparator}exmind.exe')
        .exists()) {
      return (started: false, message: '更新包中未找到 exmind.exe，已中止替换以保护现有安装');
    }

    final currentExe = File(Platform.resolvedExecutable).absolute;
    final installDir = currentExe.parent;
    final updaterSource = WindowsUpdaterLauncher.resolveUpdaterExecutable(
      payloadDir: payloadDir,
      installDir: installDir,
    );
    if (updaterSource == null) {
      return (
        started: false,
        message:
            '未找到独立更新程序 ${WindowsUpdaterLauncher.updaterExeName}，请前往 GitHub Release 下载完整安装包进行更新',
      );
    }

    // 将独立更新程序复制到安装目录与 staged 之外的临时目录运行，
    // 确保更新期间安装目录内零文件被占用，且支持更新程序自身升级。
    final tempUpdaterExe = File(
      '${parentDir.path}${Platform.pathSeparator}${WindowsUpdaterLauncher.updaterExeName}',
    );
    if (await tempUpdaterExe.exists()) {
      await tempUpdaterExe.delete();
    }
    await updaterSource.copy(tempUpdaterExe.path);

    final logPath = WindowsUpdaterLauncher.resolveDefaultLogPath();
    final updaterArgs = WindowsUpdaterLauncher.buildUpdaterArguments(
      parentPid: pid,
      sourceDir: payloadDir.absolute.path,
      targetDir: installDir.absolute.path,
      targetExe: currentExe.path,
      cleanupDir: parentDir.absolute.path,
      logPath: logPath,
    );

    await Process.start(
      tempUpdaterExe.path,
      updaterArgs,
      workingDirectory: Directory.systemTemp.path,
      mode: ProcessStartMode.detached,
    );

    Timer(const Duration(milliseconds: 220), () => exit(0));
    return (started: true, message: '独立更新程序已接管，正在自动替换并重启 ExMind...');
  }

  @override
  Future<bool> openReleasePage(Uri uri) async {
    if (Platform.isAndroid) {
      return AndroidPlatformBridge.openExternalUrl(uri.toString());
    }
    if (Platform.isWindows) {
      try {
        final encoded = IoAttachmentService.encodePowerShellUtf16Base64(
          IoAttachmentService.buildWindowsOpenUrlScript(uri),
        );
        final res = await Process.run(
          'powershell',
          <String>['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
        );
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    return false;
  }
}
