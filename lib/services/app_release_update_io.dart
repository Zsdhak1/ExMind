import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'android_platform_bridge.dart';
import 'app_release_update_service.dart';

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

  /// 优先使用已校验更新包内的新版 `exmind_updater.exe`（保障跨版本参数演进兼容），
  /// 若更新包中未包含则回退到当前安装目录副本。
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
      final stalePendingPattern = RegExp(r'\.old_pending(\.\d+)?$');
      try {
        await for (final entity in installDir.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is File &&
              stalePendingPattern.hasMatch(entity.path.toLowerCase())) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
  }
}

/// 在独立 Isolate 中流式安全解压更新 ZIP 到 [stageDirPath]，
/// 防止路径穿越、驱动器前缀、符号链接及解压炸弹占满内存或磁盘。
Future<void> unpackZipSafelyToDirectory(
  String zipPath,
  String stageDirPath, {
  int maxTotalBytes = 512 * 1024 * 1024,
}) async {
  final stageDir = Directory(stageDirPath);
  await stageDir.create(recursive: true);
  final stageCanon = await stageDir.resolveSymbolicLinks();
  final sep = Platform.pathSeparator;
  final stagePrefix = stageCanon.endsWith(sep) ? stageCanon : '$stageCanon$sep';
  final stagePrefixCmp =
      Platform.isWindows ? stagePrefix.toLowerCase() : stagePrefix;
  final drivePrefixPattern = RegExp(r'^[A-Za-z]:');

  final input = InputFileStream(zipPath);
  var totalExtracted = 0;
  try {
    final archive = ZipDecoder().decodeStream(input, verify: true);
    for (final entry in archive.files) {
      if (entry.isSymbolicLink) {
        throw FormatException('更新包包含不允许的符号链接：${entry.name}');
      }
      final normalized = entry.name.replaceAll('\\', '/');
      if (normalized.isEmpty ||
          normalized.contains('\u0000') ||
          normalized.startsWith('/') ||
          drivePrefixPattern.hasMatch(normalized)) {
        throw FormatException('更新包包含非法路径：${entry.name}');
      }
      final segments = <String>[];
      for (final rawSeg in normalized.split('/')) {
        if (rawSeg.isEmpty || rawSeg == '.') continue;
        if (rawSeg == '..') {
          throw FormatException('更新包包含越界路径：${entry.name}');
        }
        if (rawSeg.contains(':')) {
          throw FormatException('更新包包含非法路径字符：${entry.name}');
        }
        segments.add(rawSeg);
      }
      if (segments.isEmpty) continue;

      final outPath = '$stagePrefix${segments.join(sep)}';
      final resolved = File(outPath).absolute.path;
      final resolvedCmp = Platform.isWindows ? resolved.toLowerCase() : resolved;
      if (!resolvedCmp.startsWith(stagePrefixCmp)) {
        throw FormatException('更新包路径超出暂存目录：${entry.name}');
      }

      if (entry.isFile) {
        if (entry.size < 0 || entry.size > maxTotalBytes - totalExtracted) {
          throw FormatException('更新包解压总体积超过上限（${maxTotalBytes ~/ (1024 * 1024)} MB）');
        }
        final outFile = File(outPath);
        await outFile.parent.create(recursive: true);
        final rawOut = OutputFileStream(outPath);
        final boundedOut = _BoundedOutputFileStream(
          inner: rawOut,
          maxTotalBytes: maxTotalBytes,
          initialTotalBytes: totalExtracted,
        );
        var failed = false;
        try {
          entry.writeContent(boundedOut, freeMemory: true);
          boundedOut.flush();
          totalExtracted = boundedOut.totalBytes;
        } on ArchiveLimitException catch (e) {
          failed = true;
          throw FormatException(e.message);
        } catch (_) {
          failed = true;
          rethrow;
        } finally {
          boundedOut.closeSync();
          if (failed && await outFile.exists()) {
            try {
              await outFile.delete();
            } catch (_) {}
          }
        }
      } else {
        await Directory(outPath).create(recursive: true);
      }
    }
  } finally {
    await input.close();
  }
}

class _BoundedOutputFileStream extends OutputStream {
  _BoundedOutputFileStream({
    required this._inner,
    required this.maxTotalBytes,
    required int initialTotalBytes,
  })  : _totalBytes = initialTotalBytes,
        super(byteOrder: ByteOrder.littleEndian);

  final OutputFileStream _inner;
  final int maxTotalBytes;
  int _totalBytes;

  int get totalBytes => _totalBytes;

  void _consume(int count) {
    if (count < 0 || _totalBytes + count > maxTotalBytes) {
      throw ArchiveLimitException(
        '更新包解压总体积超过上限（${maxTotalBytes ~/ (1024 * 1024)} MB）',
      );
    }
    _totalBytes += count;
  }

  @override
  bool get isOpen => _inner.isOpen;

  @override
  int get length => _inner.length;

  @override
  void clear() => _inner.clear();

  @override
  void flush() => _inner.flush();

  @override
  Future<void> close() => _inner.close();

  @override
  void closeSync() => _inner.closeSync();

  @override
  void writeByte(int value) {
    _consume(1);
    _inner.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final n = length ?? bytes.length;
    _consume(n);
    _inner.writeBytes(bytes, length: n);
  }

  @override
  void writeRange(Uint8List bytes, int start, int end) {
    _consume(end - start);
    _inner.writeRange(bytes, start, end);
  }

  @override
  void writeStream(InputStream stream) {
    final held = stream.position;
    try {
      final chunk = Uint8List(16 * 1024);
      while (!stream.isEOS) {
        final got = stream.readInto(chunk, 0, chunk.length);
        if (got <= 0) break;
        writeBytes(chunk, length: got);
      }
    } finally {
      stream.setPosition(held);
    }
  }

  @override
  Uint8List subset(int start, [int? end]) => _inner.subset(start, end);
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

  static const int _maxDownloadRedirects = 5;

  @override
  Future<String> downloadToTempFile({
    required http.Client client,
    required Uri url,
    required String versionTag,
    required String fileName,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
    bool Function(Uri uri)? validateUri,
  }) async {
    final uriValidator =
        validateUri ?? AppReleaseUpdateService.isAllowedDownloadUri;
    if (!uriValidator(url)) {
      throw HttpException('拒绝访问不受信任的下载地址：$url', uri: url);
    }

    final dir = await _updateCacheDir(versionTag);
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final outFile = File('${dir.path}${Platform.pathSeparator}$safeName');
    final partFile = File('${outFile.path}.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    var currentUri = url;
    http.StreamedResponse? streamed;
    for (var hop = 0; hop <= _maxDownloadRedirects; hop++) {
      if (!uriValidator(currentUri)) {
        throw HttpException('拒绝重定向到不受信任的下载地址：$currentUri', uri: currentUri);
      }
      final req = http.Request('GET', currentUri)
        ..followRedirects = false
        ..maxRedirects = 0;
      req.headers['User-Agent'] = 'ExMind-AutoUpdater';
      final response =
          await client.send(req).timeout(const Duration(seconds: 30));
      final status = response.statusCode;
      if (status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308) {
        await response.stream.drain<void>();
        final location = (response.headers['location'] ?? '').trim();
        if (location.isEmpty) {
          throw HttpException('下载重定向缺少目标地址', uri: currentUri);
        }
        currentUri = currentUri.resolve(location);
        if (!uriValidator(currentUri)) {
          throw HttpException('拒绝重定向到不受信任的下载地址：$currentUri', uri: currentUri);
        }
        if (hop == _maxDownloadRedirects) {
          throw HttpException('下载重定向次数过多', uri: currentUri);
        }
        continue;
      }
      streamed = response;
      break;
    }

    if (streamed == null) {
      throw HttpException('下载重定向次数过多', uri: currentUri);
    }
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      await streamed.stream.drain<void>();
      throw HttpException('下载失败（HTTP ${streamed.statusCode}）', uri: currentUri);
    }

    final total = streamed.contentLength ?? 0;
    var received = 0;
    final sink = partFile.openWrite();
    var sinkClosed = false;
    try {
      await for (final chunk in streamed.stream) {
        if (isCancelled()) {
          await sink.close();
          sinkClosed = true;
          if (await partFile.exists()) await partFile.delete();
          throw StateError('cancelled');
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, total);
      }
      await sink.flush();
      await sink.close();
      sinkClosed = true;
      if (total > 0 && received != total) {
        if (await partFile.exists()) await partFile.delete();
        throw HttpException(
          '安装包下载不完整（$received / $total 字节）',
          uri: url,
        );
      }
    } catch (e) {
      if (!sinkClosed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      try {
        if (await partFile.exists()) await partFile.delete();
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

    try {
      await Isolate.run(
        () => unpackZipSafelyToDirectory(pkgFile.path, stageDir.path),
      );
    } on FormatException catch (e) {
      return (started: false, message: '更新包校验失败：${e.message}');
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
  Future<void> deleteTempFile(String path) async {
    if (path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // 忽略临时文件清理异常，下次启动还会兜底清理
    }
  }

  @override
  Future<bool> openReleasePage(Uri uri) async {
    if (!AppReleaseUpdateService.isAllowedExternalHttpUri(uri)) {
      return false;
    }
    if (Platform.isAndroid) {
      return AndroidPlatformBridge.openExternalUrl(uri.toString());
    }
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
