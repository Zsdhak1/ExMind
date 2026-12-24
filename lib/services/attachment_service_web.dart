import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../models/mind_node.dart';
import 'attachment_service.dart';
import 'media_preview_service.dart';
import 'thumbnail_service.dart';

AttachmentService createPlatformAttachmentService() => WebAttachmentService();

/// 网页端附件服务：
/// - 支持通过浏览器 `<input type="file" multiple>` 选取本地文件，并在安全体积上限（20 MB）内为可预览类型异步生成紧凑缩略图；
/// - 打开本机磁盘路径与定位文件夹保持清晰降级提示。
class WebAttachmentService implements AttachmentService {
  static const int _maxSafeReadBytes = 20 * 1024 * 1024;

  @override
  bool get supportsLocalFiles => false;

  @override
  Future<List<PickedLocalFile>> pickLocalFiles() async {
    final files = await _pickBrowserFiles();
    if (files.isEmpty) return const <PickedLocalFile>[];

    final out = <PickedLocalFile>[];
    for (final file in files) {
      final name = file.name.trim().isEmpty ? '未命名文件' : file.name.trim();
      final mime = file.type.trim().isNotEmpty
          ? file.type.trim()
          : inferMimeFromName(name);
      final size = file.size;
      final badge = describeFileType(name, mime);

      CachedThumbnail? thumb;
      if (badge.supportsInlinePreview &&
          size > 0 &&
          size <= _maxSafeReadBytes) {
        try {
          final buffer = await file.arrayBuffer().toDart;
          final bytes = buffer.toDart.asUint8List();
          final sourceKey = 'web_file|$name|$size|${file.lastModified}';
          thumb = await ThumbnailService.instance.generateFileThumbnailFromBytes(
            bytes,
            fileName: name,
            sourceKey: sourceKey,
            mimeType: mime,
          );
        } catch (_) {
          thumb = null;
        }
      }

      out.add(
        PickedLocalFile(
          name: name,
          path: '',
          mimeType: mime,
          sizeBytes: size > 0 ? size : null,
          thumbnailBase64: thumb?.base64Data,
          thumbnailMime: thumb?.mimeType,
          thumbnailWidth: thumb?.width,
          thumbnailHeight: thumb?.height,
          thumbnailSourceKey: thumb?.sourceKey,
        ),
      );
    }
    return out;
  }

  @override
  Future<AttachmentActionResult> openAttachment(AttachmentRef attachment) async {
    final url = attachment.webFallbackUrl?.trim();
    if (url != null && url.isNotEmpty) {
      return AttachmentActionResult.ok('在线链接：$url');
    }
    return const AttachmentActionResult.fail(
      '网页端无法直接打开本机文件，请在 Windows 桌面端打开，或为此附件补充在线链接',
    );
  }

  @override
  Future<AttachmentActionResult> revealInFolder(String localPath) async {
    return const AttachmentActionResult.fail('网页端不支持打开本机文件夹');
  }

  Future<List<web.File>> _pickBrowserFiles() {
    final completer = Completer<List<web.File>>();
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..multiple = true;
    input.style.display = 'none';
    web.document.body?.append(input);

    var finished = false;
    Timer? focusFallbackTimer;
    late final JSFunction onChange;
    late final JSFunction onCancel;
    late final JSFunction onWindowFocus;

    void finish(List<web.File> result) {
      if (finished) return;
      finished = true;
      focusFallbackTimer?.cancel();
      input.removeEventListener('change', onChange);
      input.removeEventListener('cancel', onCancel);
      web.window.removeEventListener('focus', onWindowFocus);
      input.remove();
      if (!completer.isCompleted) completer.complete(result);
    }

    List<web.File> readInputFiles() {
      final list = input.files;
      if (list == null || list.length == 0) return const <web.File>[];
      final res = <web.File>[];
      for (var i = 0; i < list.length; i++) {
        final f = list.item(i);
        if (f != null) res.add(f);
      }
      return res;
    }

    onChange = ((web.Event _) {
      finish(readInputFiles());
    }).toJS;

    onCancel = ((web.Event _) {
      finish(const <web.File>[]);
    }).toJS;

    onWindowFocus = ((web.Event _) {
      focusFallbackTimer?.cancel();
      focusFallbackTimer = Timer(const Duration(milliseconds: 650), () {
        finish(readInputFiles());
      });
    }).toJS;

    input.addEventListener('change', onChange);
    input.addEventListener('cancel', onCancel);
    web.window.addEventListener('focus', onWindowFocus);
    input.click();

    return completer.future;
  }
}
