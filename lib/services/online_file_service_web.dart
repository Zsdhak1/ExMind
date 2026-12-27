import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'online_file_service.dart';

OnlineFileService createPlatformOnlineFileService() => WebOnlineFileService();

/// 网页端在线文件实现：从浏览器内存缓存读选取文件，并通过新标签页或 Blob URL 在线查看。
class WebOnlineFileService extends OnlineFileService {
  @override
  Future<Uint8List?> readLocalFileBytes(
    String? localPath, {
    String? webMemoryKey,
    int maxBytes = OnlineFileService.maxOnlineFileBytes,
  }) async {
    final bytes = getPickedWebFileBytes(webMemoryKey);
    if (bytes == null || bytes.isEmpty || bytes.length > maxBytes) {
      return null;
    }
    return bytes;
  }

  @override
  Future<bool> openOnlineFileInBrowser({
    String? onlineUrl,
    Uint8List? bytes,
    required String fileName,
    String? mimeType,
  }) async {
    final url = onlineUrl?.trim() ?? '';
    if (OnlineFileService.isSafeHttpUrl(url)) {
      final opened = web.window.open(url, '_blank', 'noopener,noreferrer');
      if (opened != null) return true;
    }
    if (bytes != null && bytes.isNotEmpty) {
      final safeMime = _safeBrowserPreviewMime(mimeType, fileName);
      final blob = web.Blob(
        <JSAny>[bytes.toJS].toJS,
        web.BlobPropertyBag(type: safeMime),
      );
      final objectUrl = web.URL.createObjectURL(blob);
      final opened =
          web.window.open(objectUrl, '_blank', 'noopener,noreferrer');
      Future<void>.delayed(const Duration(seconds: 60), () {
        web.URL.revokeObjectURL(objectUrl);
      });
      return opened != null;
    }
    return false;
  }

  static String _safeBrowserPreviewMime(String? mimeType, String fileName) {
    final lower = (mimeType ?? '').split(';').first.trim().toLowerCase();
    const safeMimes = <String>{
      'application/pdf',
      'image/png',
      'image/jpeg',
      'image/webp',
      'image/gif',
      'text/plain',
      'text/markdown',
      'application/json',
      'text/csv',
    };
    if (safeMimes.contains(lower)) return lower;
    final name = fileName.trim().toLowerCase();
    if (name.endsWith('.pdf')) return 'application/pdf';
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) return 'image/jpeg';
    if (name.endsWith('.webp')) return 'image/webp';
    if (name.endsWith('.gif')) return 'image/gif';
    if (name.endsWith('.md') || name.endsWith('.txt')) return 'text/plain';
    return 'application/octet-stream';
  }
}
