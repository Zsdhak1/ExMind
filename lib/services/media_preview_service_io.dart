import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:uuid/uuid.dart';

import 'android_platform_bridge.dart';
import 'file_path_security.dart';
import 'media_preview_service.dart';

MediaPreviewService createPlatformMediaPreviewService() =>
    IoMediaPreviewService();

/// 桌面端真实媒体与文档预览实现：
/// - 图片：Windows 文件选择器 + 剪贴板 PNG 导出到应用媒体目录 + 头部秒探像素尺寸；
/// - PDF：pdfrx (PDFium) 后台离屏渲染页图 + 双层缓存；
/// - PPT/PPTX/DOCX：优先本机 PowerPoint COM / LibreOffice 无头转 PDF 缓存复用 PDFium 逐页高保真渲染，
///   无 Office 环境自动降级为纯 Dart ZIP 缩略图与结构文本预览；
/// - 文本/Markdown/代码：有界异步读取前 12 KB。
class IoMediaPreviewService implements MediaPreviewService {
  static const Uuid _uuid = Uuid();
  static const int _maxTextPreviewBytes = 12 * 1024;

  final BoundedLruCache<String, FilePreviewResult> _previewCache =
      BoundedLruCache<String, FilePreviewResult>(maxEntries: 36);
  final Map<String, String> _latestSyncKeyByTarget = <String, String>{};
  final Map<String, Future<FilePreviewResult>> _inflight =
      <String, Future<FilePreviewResult>>{};
  final Map<String, Future<String?>> _officeConvertInflight =
      <String, Future<String?>>{};
  final AsyncPermitPool _renderPool = AsyncPermitPool(2);
  bool _pdfrxReady = false;
  bool? _hasSoffice;
  int _pdfWritesSincePrune = 0;
  bool _pruningCache = false;

  static const int _maxCachedPdfFiles = 64;
  static const int _maxCachedPdfBytes = 200 * 1024 * 1024;
  static const Duration _officeConvertTimeout = Duration(seconds: 25);

  @override
  bool get supportsLocalMedia => true;

  @override
  void clearMemoryCache() {
    _previewCache.clear();
    _latestSyncKeyByTarget.clear();
  }

  String _bytesCacheKey(String cacheKey, int page, int targetWidth) =>
      'bytes|$cacheKey|$page|$targetWidth';

  @override
  FilePreviewResult? getCachedBytesPreviewSync({
    required String cacheKey,
    int page = 1,
    int targetWidth = 520,
  }) {
    if (cacheKey.trim().isEmpty) return null;
    return _previewCache.get(_bytesCacheKey(cacheKey, page, targetWidth));
  }

  @override
  Future<FilePreviewResult> loadFilePreviewFromBytes({
    required String cacheKey,
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    int page = 1,
    int targetWidth = 520,
  }) {
    final fullKey = _bytesCacheKey(cacheKey, page, targetWidth);
    final cached = _previewCache.get(fullKey);
    if (cached != null) return Future<FilePreviewResult>.value(cached);
    final pending = _inflight[fullKey];
    if (pending != null) return pending;

    final badge = describeFileType(fileName, mimeType);
    final future = _renderPool.run(() async {
      FilePreviewResult result;
      if (badge.category == 'pdf') {
        try {
          final cacheDir = await _previewCacheDir();
          final hash = _fnv1aHex(cacheKey);
          final outPdf = File(
            '${cacheDir.path}${Platform.pathSeparator}online_$hash.pdf',
          );
          if (!await outPdf.exists() || await outPdf.length() != bytes.length) {
            await outPdf.writeAsBytes(bytes, flush: true);
            _schedulePreviewCachePrune(cacheDir);
          }
          result = await _renderPdfPage(
            pdfPath: outPdf.path,
            page: page,
            targetWidth: targetWidth,
            modeLabel: '在线 PDF 预览',
          );
        } catch (e) {
          result = FilePreviewResult(
            status: FilePreviewStatus.error,
            message: '在线 PDF 预览失败：$e',
          );
        }
      } else {
        result = previewFileBytesCommon(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          page: page,
          maxTextBytes: _maxTextPreviewBytes,
        );
      }
      if (result.status != FilePreviewStatus.error) {
        _previewCache.put(fullKey, result);
      }
      return result;
    });
    _inflight[fullKey] = future;
    future.whenComplete(() => _inflight.remove(fullKey));
    return future;
  }

  Future<Directory> _mediaDirForProject(String projectId) async {
    final safeProject =
        projectId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final support = await getApplicationSupportDirectory();
    final dir = Directory(
      '${support.path}${Platform.pathSeparator}media${Platform.pathSeparator}$safeProject',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _previewCacheDir() async {
    final temp = await getTemporaryDirectory();
    final dir = Directory(
      '${temp.path}${Platform.pathSeparator}exmind_preview_cache',
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<List<PickedImageFile>> pickImageFiles() async {
    if (Platform.isAndroid) {
      final picked = await AndroidPlatformBridge.pickFiles(
        mimeTypes: const <String>['image/*'],
        allowMultiple: true,
        targetSubdir: 'media',
      );
      final out = <PickedImageFile>[];
      for (final item in picked) {
        final stat = await statLocalFile(item.path);
        final dims = await probeImageFileDimensions(item.path);
        out.add(
          PickedImageFile(
            name: item.name,
            localPath: item.path,
            naturalWidth: dims?.width,
            naturalHeight: dims?.height,
            sizeBytes: stat.sizeBytes,
          ),
        );
      }
      return out;
    }
    if (!Platform.isWindows) return const <PickedImageFile>[];
    const script = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = '选择要插入画布的图片'
$dialog.Multiselect = $true
$dialog.Filter = '图片文件 (*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp)|*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp|所有文件 (*.*)|*.*'
$result = $dialog.ShowDialog()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  $dialog.FileNames | ForEach-Object { Write-Output $_ }
}
''';
    try {
      final result = await Process.run(
        'powershell',
        <String>['-NoProfile', '-NonInteractive', '-STA', '-Command', script],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) return const <PickedImageFile>[];
      final paths = LineSplitter.split(result.stdout.toString())
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final out = <PickedImageFile>[];
      for (final path in paths) {
        final stat = await statLocalFile(path);
        final dims = await probeImageFileDimensions(path);
        out.add(
          PickedImageFile(
            name: _basename(path),
            localPath: path,
            naturalWidth: dims?.width,
            naturalHeight: dims?.height,
            sizeBytes: stat.sizeBytes,
          ),
        );
      }
      return out;
    } catch (_) {
      return const <PickedImageFile>[];
    }
  }

  @override
  Future<PickedImageFile?> readClipboardImageToFile(String projectId) async {
    if (!Platform.isWindows) return null;
    try {
      final dir = await _mediaDirForProject(projectId);
      final fileName = 'clip_${_uuid.v4().substring(0, 8)}.png';
      final outPath = '${dir.path}${Platform.pathSeparator}$fileName';
      const script = r'''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
  $img = [System.Windows.Forms.Clipboard]::GetImage()
  if ($null -ne $img) {
    $img.Save($env:EXMIND_CLIP_OUT, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output "$($img.Width)x$($img.Height)"
    $img.Dispose()
  }
}
''';
      final res = await Process.run(
        'powershell',
        const <String>[
          '-NoProfile',
          '-NonInteractive',
          '-STA',
          '-Command',
          script,
        ],
        environment: <String, String>{'EXMIND_CLIP_OUT': outPath},
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (res.exitCode != 0) return null;
      final outFile = File(outPath);
      if (!await outFile.exists()) return null;
      final dims = await probeImageFileDimensions(outPath);
      final stat = await statLocalFile(outPath);
      return PickedImageFile(
        name: '剪贴板图片',
        localPath: outPath,
        managedPath: outPath,
        naturalWidth: dims?.width,
        naturalHeight: dims?.height,
        sizeBytes: stat.sizeBytes,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<LocalFileStatInfo> statLocalFile(String localPath) async {
    final trimmed = localPath.trim();
    if (trimmed.isEmpty ||
        !FilePathSecurity.validateLocalPathForRead(trimmed).isAllowed) {
      return const LocalFileStatInfo(exists: false);
    }
    try {
      final file = File(trimmed);
      if (!await file.exists()) {
        return const LocalFileStatInfo(exists: false);
      }
      final stat = await file.stat();
      return LocalFileStatInfo(
        exists: true,
        sizeBytes: stat.size,
        modifiedMs: stat.modified.millisecondsSinceEpoch,
      );
    } catch (_) {
      return const LocalFileStatInfo(exists: false);
    }
  }

  @override
  Future<({double width, double height})?> probeImageFileDimensions(
    String localPath,
  ) async {
    final trimmed = localPath.trim();
    if (trimmed.isEmpty ||
        !FilePathSecurity.validateLocalPathForRead(trimmed).isAllowed) {
      return null;
    }
    try {
      final file = File(trimmed);
      if (!await file.exists()) return null;
      final raf = await file.open();
      try {
        // 读取前 64KB 足够覆盖绝大多数 PNG/JPEG(EXIF)/GIF/BMP/WebP 头部
        final header = await raf.read(65536);
        return probeImageHeaderBytes(header);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return null;
    }
  }

  String _syncTargetKey(String path, int page, int targetWidth) {
    final safePage = page < 1 ? 1 : page;
    final bucketWidth = ((targetWidth / 80).ceil() * 80).clamp(240, 1440);
    return '$path|p$safePage|w$bucketWidth';
  }

  @override
  FilePreviewResult? getCachedPreviewSync({
    required String? localPath,
    int page = 1,
    int targetWidth = 520,
  }) {
    final path = localPath?.trim() ?? '';
    if (path.isEmpty) return null;
    final targetKey = _syncTargetKey(path, page, targetWidth);
    final cacheKey = _latestSyncKeyByTarget[targetKey];
    if (cacheKey == null) return null;
    final cached = _previewCache.get(cacheKey);
    if (cached == null) {
      _latestSyncKeyByTarget.remove(targetKey);
      return null;
    }
    return cached;
  }

  @override
  Future<FilePreviewResult> loadFilePreview({
    required String? localPath,
    required String fileName,
    String? mimeType,
    int page = 1,
    int targetWidth = 520,
    bool allowOfficeAutomation = true,
  }) async {
    final path = localPath?.trim() ?? '';
    if (path.isEmpty) {
      return const FilePreviewResult(
        status: FilePreviewStatus.missing,
        message: '未关联本地文件路径',
      );
    }
    final validation = FilePathSecurity.validateLocalPathForRead(path);
    if (!validation.isAllowed) {
      return FilePreviewResult(
        status: FilePreviewStatus.unsupported,
        message: validation.reason ?? '出于安全策略，已阻止访问该文件路径',
      );
    }
    final stat = await statLocalFile(path);
    if (!stat.exists) {
      _latestSyncKeyByTarget.removeWhere((k, _) => k.startsWith('$path|'));
      return FilePreviewResult(
        status: FilePreviewStatus.missing,
        message: '文件已移动或不存在：$path',
      );
    }

    final safePage = page < 1 ? 1 : page;
    final bucketWidth = ((targetWidth / 80).ceil() * 80).clamp(240, 1440);
    final targetKey = '$path|p$safePage|w$bucketWidth';
    final cacheKey =
        '$path|${stat.modifiedMs}|${stat.sizeBytes}|p$safePage|w$bucketWidth';
    final cached = _previewCache.get(cacheKey);
    if (cached != null) {
      _latestSyncKeyByTarget[targetKey] = cacheKey;
      return cached;
    }

    final existing = _inflight[cacheKey];
    if (existing != null) return existing;

    final future = _renderPool.run(() async {
      final res = await _computePreview(
        path: path,
        fileName: fileName,
        mimeType: mimeType,
        stat: stat,
        page: safePage,
        targetWidth: bucketWidth,
        allowOfficeAutomation: allowOfficeAutomation,
      );
      if (res.status == FilePreviewStatus.readyImage ||
          res.status == FilePreviewStatus.readyText ||
          res.status == FilePreviewStatus.readySlideOutline) {
        _previewCache.put(cacheKey, res);
        _latestSyncKeyByTarget[targetKey] = cacheKey;
      }
      return res;
    });
    _inflight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inflight.remove(cacheKey);
    }
  }

  Future<FilePreviewResult> _computePreview({
    required String path,
    required String fileName,
    required String? mimeType,
    required LocalFileStatInfo stat,
    required int page,
    required int targetWidth,
    required bool allowOfficeAutomation,
  }) async {
    final badge = describeFileType(fileName, mimeType);
    switch (badge.category) {
      case 'pdf':
        return _renderPdfPage(
          pdfPath: path,
          page: page,
          targetWidth: targetWidth,
          modeLabel: 'PDF 预览',
        );
      case 'ppt':
        final convertedPdf = allowOfficeAutomation
            ? await _convertOfficeToCachedPdf(path, stat)
            : null;
        if (convertedPdf != null) {
          return _renderPdfPage(
            pdfPath: convertedPdf,
            page: page,
            targetWidth: targetWidth,
            modeLabel: 'PPT 幻灯片预览',
          );
        }
        if (FilePathSecurity.extractNormalizedExtension(path) == 'pptx') {
          final bytes = await File(path).readAsBytes();
          return parsePptxBytesFallback(bytes, page: page);
        }
        return const FilePreviewResult(
          status: FilePreviewStatus.unsupported,
          message: '当前环境未检测到 PowerPoint / LibreOffice，旧版 .ppt 暂需使用系统程序打开',
        );
      case 'doc':
        final convertedPdf = allowOfficeAutomation
            ? await _convertOfficeToCachedPdf(path, stat)
            : null;
        if (convertedPdf != null) {
          return _renderPdfPage(
            pdfPath: convertedPdf,
            page: page,
            targetWidth: targetWidth,
            modeLabel: 'DOC 文档预览',
          );
        }
        if (FilePathSecurity.extractNormalizedExtension(path) == 'docx') {
          final bytes = await File(path).readAsBytes();
          return parseDocxBytesFallback(bytes);
        }
        return const FilePreviewResult(
          status: FilePreviewStatus.unsupported,
          message: '当前环境未检测到 Office / LibreOffice，请使用系统程序打开',
        );
      case 'image':
        try {
          final dims = await probeImageFileDimensions(path);
          final ratio = (dims != null && dims.height > 0)
              ? (dims.width / dims.height).clamp(0.45, 2.5)
              : 1.5;
          final bytes = await File(path).readAsBytes();
          return FilePreviewResult(
            status: FilePreviewStatus.readyImage,
            imageBytes: bytes,
            pageIndex: 1,
            pageCount: 1,
            aspectRatio: ratio,
            modeLabel: '图片预览',
          );
        } catch (e) {
          return FilePreviewResult(
            status: FilePreviewStatus.error,
            message: '读取图片失败：$e',
          );
        }
      case 'text':
        return _readTextPreview(path, stat);
      default:
        return FilePreviewResult(
          status: FilePreviewStatus.unsupported,
          message: '${badge.shortLabel} 文件暂不支持内嵌直览，可点击右上角用系统程序打开',
        );
    }
  }

  Future<void> _ensurePdfrxInitialized() async {
    if (_pdfrxReady) return;
    await pdfrxFlutterInitialize();
    _pdfrxReady = true;
  }

  Future<FilePreviewResult> _renderPdfPage({
    required String pdfPath,
    required int page,
    required int targetWidth,
    required String modeLabel,
  }) async {
    try {
      await _ensurePdfrxInitialized();
      final doc = await PdfDocument.openFile(pdfPath);
      try {
        final total = doc.pages.length;
        if (total <= 0) {
          return const FilePreviewResult(
            status: FilePreviewStatus.error,
            message: 'PDF 文档不包含可渲染页面',
          );
        }
        final clamped = page.clamp(1, total);
        final pdfPage = doc.pages[clamped - 1];
        final ratio = pdfPage.height > 0
            ? (pdfPage.width / pdfPage.height).clamp(0.45, 2.4)
            : 0.78;
        final renderW = targetWidth.clamp(240, 1440);
        final renderH = (renderW / ratio).round().clamp(160, 1800);
        final uiImage = await pdfPage.renderForDisplay(
          width: renderW,
          height: renderH,
          fullWidth: renderW.toDouble(),
          fullHeight: renderH.toDouble(),
          backgroundColor: 0xFFFFFFFF,
        );
        if (uiImage == null) {
          return const FilePreviewResult(
            status: FilePreviewStatus.error,
            message: 'PDF 页面渲染失败',
          );
        }
        try {
          final byteData =
              await uiImage.toByteData(format: ui.ImageByteFormat.png);
          final png = byteData?.buffer.asUint8List();
          if (png == null || png.isEmpty) {
            return const FilePreviewResult(
              status: FilePreviewStatus.error,
              message: 'PDF 页面编码失败',
            );
          }
          return FilePreviewResult(
            status: FilePreviewStatus.readyImage,
            imageBytes: png,
            pageIndex: clamped,
            pageCount: total,
            aspectRatio: ratio,
            modeLabel: modeLabel,
          );
        } finally {
          uiImage.dispose();
        }
      } finally {
        await doc.dispose();
      }
    } catch (e) {
      return FilePreviewResult(
        status: FilePreviewStatus.error,
        message: 'PDF 预览失败：$e',
      );
    }
  }

  /// 校验并解析可用于本机 Office 自动转 PDF 的规范化本地文件路径。
  ///
  /// 拒绝 UNC/设备路径、不存在或非普通文件、符号链接指向 UNC/设备路径，
  /// 以及规范化路径扩展名不在 Office 白名单内的文件。
  static String? verifyOfficeConversionSourcePath(String sourcePath) {
    final trimmed = sourcePath.trim();
    if (!FilePathSecurity.validateLocalPathForRead(trimmed).isAllowed) {
      return null;
    }
    try {
      final file = File(trimmed);
      if (!file.existsSync()) return null;
      final canonical = file.resolveSymbolicLinksSync();
      if (!FilePathSecurity.validateLocalPathForRead(canonical).isAllowed) {
        return null;
      }
      if (!FilePathSecurity.isAllowedOfficeConversionExtension(canonical)) {
        return null;
      }
      if (FileSystemEntity.typeSync(canonical) != FileSystemEntityType.file) {
        return null;
      }
      return canonical;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _convertOfficeToCachedPdf(
    String sourcePath,
    LocalFileStatInfo stat,
  ) async {
    if (!Platform.isWindows) return null;
    final verifiedSource = verifyOfficeConversionSourcePath(sourcePath);
    if (verifiedSource == null) return null;
    final key =
        '${verifiedSource.toLowerCase()}|${stat.modifiedMs}|${stat.sizeBytes}';
    final hash = _fnv1aHex(key);
    final cacheDir = await _previewCacheDir();
    final outPdf = File('${cacheDir.path}${Platform.pathSeparator}$hash.pdf');
    if (await outPdf.exists() && await outPdf.length() > 100) {
      return outPdf.path;
    }

    final existing = _officeConvertInflight[hash];
    if (existing != null) return existing;

    final future = _runOfficePdfConversion(verifiedSource, outPdf);
    _officeConvertInflight[hash] = future;
    try {
      return await future;
    } finally {
      _officeConvertInflight.remove(hash);
    }
  }

  Future<int> _runProcessWithTimeout(
    String executable,
    List<String> arguments, {
    Map<String, String>? environment,
    required Duration timeout,
  }) async {
    final proc = await Process.start(
      executable,
      arguments,
      environment: environment,
    );
    final stdoutDrain = proc.stdout.drain<void>().catchError((_) {});
    final stderrDrain = proc.stderr.drain<void>().catchError((_) {});
    try {
      final exitCode = await proc.exitCode.timeout(timeout);
      await Future.wait(<Future<void>>[
        stdoutDrain.timeout(const Duration(seconds: 2), onTimeout: () {}),
        stderrDrain.timeout(const Duration(seconds: 2), onTimeout: () {}),
      ]);
      return exitCode;
    } on TimeoutException {
      proc.kill();
      await proc.exitCode.timeout(
        const Duration(seconds: 3),
        onTimeout: () => -1,
      );
      rethrow;
    }
  }

  void _schedulePreviewCachePrune(Directory dir) {
    _pdfWritesSincePrune = (_pdfWritesSincePrune + 1) % 8;
    if (_pdfWritesSincePrune == 1) {
      unawaited(_prunePreviewCacheDir(dir));
    }
  }

  Future<void> _prunePreviewCacheDir(Directory dir) async {
    if (_pruningCache) return;
    _pruningCache = true;
    try {
      if (!await dir.exists()) return;
      final entries = <({File file, DateTime modified, int size})>[];
      var totalBytes = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        if (!entity.path.toLowerCase().endsWith('.pdf')) continue;
        try {
          final stat = await entity.stat();
          entries.add((
            file: entity,
            modified: stat.modified,
            size: stat.size,
          ));
          totalBytes += stat.size;
        } catch (_) {}
      }
      if (entries.length <= _maxCachedPdfFiles &&
          totalBytes <= _maxCachedPdfBytes) {
        return;
      }
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      var count = entries.length;
      for (final item in entries) {
        if (count <= _maxCachedPdfFiles && totalBytes <= _maxCachedPdfBytes) {
          break;
        }
        try {
          await item.file.delete();
          count--;
          totalBytes -= item.size;
        } catch (_) {
          // 文件可能正被预览器占用，跳过留待下次清理
        }
      }
    } catch (_) {
      // 忽略缓存清理异常
    } finally {
      _pruningCache = false;
    }
  }

  Future<String?> _runOfficePdfConversion(String sourcePath, File outPdf) async {
    final verifiedSource = verifyOfficeConversionSourcePath(sourcePath);
    if (verifiedSource == null) return null;

    // 1. 优先尝试 LibreOffice 无头转换（完全无窗口闪动、速度快）
    if (_hasSoffice != false) {
      try {
        final which = await Process.run('where', <String>['soffice']);
        _hasSoffice = which.exitCode == 0;
      } catch (_) {
        _hasSoffice = false;
      }
    }
    if (_hasSoffice == true) {
      final tempSub = Directory(
        '${outPdf.parent.path}${Platform.pathSeparator}lo_${_uuid.v4().substring(0, 6)}',
      );
      final tempOut = File(
        '${outPdf.path}.${_uuid.v4().substring(0, 6)}.tmp',
      );
      try {
        await tempSub.create(recursive: true);
        final exitCode = await _runProcessWithTimeout(
          'soffice',
          <String>[
            '--headless',
            '--convert-to',
            'pdf',
            '--outdir',
            tempSub.path,
            verifiedSource,
          ],
          timeout: _officeConvertTimeout,
        );
        if (exitCode == 0) {
          final pdfs = tempSub
              .listSync()
              .whereType<File>()
              .where((f) => f.path.toLowerCase().endsWith('.pdf'))
              .toList();
          if (pdfs.isNotEmpty) {
            await pdfs.first.copy(tempOut.path);
            if (await tempOut.length() > 100) {
              await tempOut.rename(outPdf.path);
              _schedulePreviewCachePrune(outPdf.parent);
              return outPdf.path;
            }
          }
        }
      } catch (_) {
        // 继续尝试 PowerPoint / Word COM
      } finally {
        if (await tempOut.exists()) {
          try {
            await tempOut.delete();
          } catch (_) {}
        }
        if (await tempSub.exists()) {
          try {
            await tempSub.delete(recursive: true);
          } catch (_) {}
        }
      }
    }

    // 2. Windows PowerPoint / Word COM 后台导出 PDF（不弹窗）
    final ext = FilePathSecurity.extractNormalizedExtension(verifiedSource);
    final isPpt = ext == 'ppt' || ext == 'pptx' || ext == 'ppsx';
    final isDoc = ext == 'doc' || ext == 'docx';
    if (!isPpt && !isDoc) return null;

    final script = isPpt
        ? r'''
$app = $null
$pres = $null
try {
  $app = New-Object -ComObject PowerPoint.Application
  $pres = $app.Presentations.Open($env:EXMIND_OFFICE_SRC, -1, 0, 0)
  $pres.SaveAs($env:EXMIND_OFFICE_DST, 32)
} finally {
  if ($null -ne $pres) { try { $pres.Close() } catch {} }
  if ($null -ne $app) { try { $app.Quit() } catch {} }
}
'''
        : r'''
$app = $null
$doc = $null
try {
  $app = New-Object -ComObject Word.Application
  $app.Visible = $false
  $doc = $app.Documents.Open($env:EXMIND_OFFICE_SRC, $false, $true)
  $doc.SaveAs2($env:EXMIND_OFFICE_DST, 17)
} finally {
  if ($null -ne $doc) { try { $doc.Close($false) } catch {} }
  if ($null -ne $app) { try { $app.Quit() } catch {} }
}
''';

    final tempOut = File(
      '${outPdf.path}.${_uuid.v4().substring(0, 6)}.tmp',
    );
    try {
      final exitCode = await _runProcessWithTimeout(
        'powershell',
        <String>[
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          script,
        ],
        environment: <String, String>{
          'EXMIND_OFFICE_SRC': verifiedSource,
          'EXMIND_OFFICE_DST': tempOut.path,
        },
        timeout: _officeConvertTimeout,
      );
      if (exitCode == 0 &&
          await tempOut.exists() &&
          await tempOut.length() > 100) {
        await tempOut.rename(outPdf.path);
        _schedulePreviewCachePrune(outPdf.parent);
        return outPdf.path;
      }
    } catch (_) {
      // 回落到纯 Dart 兜底
    } finally {
      if (await tempOut.exists()) {
        try {
          await tempOut.delete();
        } catch (_) {}
      }
    }
    return null;
  }

  Future<FilePreviewResult> _readTextPreview(
    String path,
    LocalFileStatInfo stat,
  ) async {
    try {
      final file = File(path);
      final raf = await file.open();
      late Uint8List bytes;
      try {
        bytes = await raf.read(_maxTextPreviewBytes);
      } finally {
        await raf.close();
      }
      final truncated = (stat.sizeBytes ?? bytes.length) > _maxTextPreviewBytes;
      final text = utf8.decode(bytes, allowMalformed: true);
      final lines = LineSplitter.split(text).take(36).toList();
      return FilePreviewResult(
        status: FilePreviewStatus.readyText,
        textContent: lines.isEmpty ? '（空文件）' : lines.join('\n'),
        pageIndex: 1,
        pageCount: 1,
        aspectRatio: 1.28,
        modeLabel: '文本预览',
        truncated: truncated || lines.length >= 36,
      );
    } catch (e) {
      return FilePreviewResult(
        status: FilePreviewStatus.error,
        message: '读取文本失败：$e',
      );
    }
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    if (idx < 0 || idx == normalized.length - 1) return path;
    return normalized.substring(idx + 1);
  }

  static String _fnv1aHex(String input) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
