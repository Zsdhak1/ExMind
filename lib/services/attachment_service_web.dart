import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../models/mind_node.dart';
import 'attachment_service.dart';
import 'media_preview_service.dart';
import 'online_file_service.dart';
import 'thumbnail_service.dart';
import 'web_file_picker_helper.dart';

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
    final files = await pickBrowserFiles(multiple: true);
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
      String? webMemoryKey;
      if (size > 0 && size <= _maxSafeReadBytes) {
        try {
          final buffer = await file.arrayBuffer().toDart;
          final bytes = buffer.toDart.asUint8List();
          final sourceKey = 'web_file|$name|$size|${file.lastModified}';
          webMemoryKey = sourceKey;
          OnlineFileService.instance.registerPickedWebFileBytes(
            sourceKey,
            bytes,
          );
          if (badge.supportsInlinePreview) {
            thumb =
                await ThumbnailService.instance.generateFileThumbnailFromBytes(
              bytes,
              fileName: name,
              sourceKey: sourceKey,
              mimeType: mime,
            );
          }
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
          webMemoryKey: webMemoryKey,
        ),
      );
    }
    return out;
  }

  @override
  Future<AttachmentActionResult> openAttachment(AttachmentRef attachment) async {
    final url = attachment.webFallbackUrl?.trim();
    if (url != null && url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      final scheme = uri?.scheme.toLowerCase() ?? '';
      final isValid = uri != null &&
          (((scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty) ||
              scheme == 'mailto');
      if (!isValid) {
        return const AttachmentActionResult.fail(
          '链接格式无效（仅支持 http://、https:// 或 mailto:）',
        );
      }
      final opened =
          web.window.open(uri.toString(), '_blank', 'noopener,noreferrer');
      if (opened != null) {
        return AttachmentActionResult.ok('已在新标签页打开 ${attachment.name}');
      }
      return const AttachmentActionResult.fail(
        '浏览器已拦截新标签页打开，请允许弹窗或复制链接手动访问',
      );
    }
    return const AttachmentActionResult.fail(
      '网页端无法直接打开本机文件，请在 Windows 桌面端打开，或为此附件补充在线链接',
    );
  }

  @override
  Future<AttachmentActionResult> revealInFolder(String localPath) async {
    return const AttachmentActionResult.fail('网页端不支持打开本机文件夹');
  }
}
