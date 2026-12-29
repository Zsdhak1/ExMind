import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/mind_node.dart';
import 'attachment_service.dart';
import 'file_path_security.dart';
import 'online_file_service.dart';

OnlineFileService createPlatformOnlineFileService() => IoOnlineFileService();

/// 桌面与移动端在线文件实现：有界读盘 + 系统浏览器/默认应用打开。
class IoOnlineFileService extends OnlineFileService {
  @override
  Future<Uint8List?> readLocalFileBytes(
    String? localPath, {
    String? webMemoryKey,
    int maxBytes = OnlineFileService.maxOnlineFileBytes,
  }) async {
    final path = localPath?.trim();
    if (path != null && path.isNotEmpty) {
      if (FilePathSecurity.isBlockedUncOrDevicePath(path)) {
        return null;
      }
      final file = File(path);
      if (await file.exists()) {
        final len = await file.length();
        if (len <= 0 || len > maxBytes) return null;
        return file.readAsBytes();
      }
    }
    return getPickedWebFileBytes(webMemoryKey);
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
      final uri = Uri.parse(url);
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    }
    if (bytes != null && bytes.isNotEmpty) {
      if (!FilePathSecurity.isAllowedOnlineOpenExtension(fileName)) {
        return false;
      }
      final resolvedName = FilePathSecurity.sanitizeOnlineOpenFileName(fileName);
      if (resolvedName.isEmpty ||
          !FilePathSecurity.isAllowedOnlineOpenExtension(resolvedName)) {
        return false;
      }
      try {
        final temp = await getTemporaryDirectory();
        final dir = Directory(
          '${temp.path}${Platform.pathSeparator}exmind_online_open',
        );
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final hash = OnlineFileService.computeSha256Hex(bytes).substring(0, 12);
        final outFile = File(
          '${dir.path}${Platform.pathSeparator}${hash}_$resolvedName',
        );
        if (!await outFile.exists()) {
          await outFile.writeAsBytes(bytes, flush: true);
        }
        final res = await AttachmentService.instance.openAttachment(
          AttachmentRef(
            id: hash,
            name: resolvedName,
            localPath: outFile.path,
            mimeType: mimeType,
          ),
        );
        return res.ok;
      } catch (_) {
        return false;
      }
    }
    return false;
  }
}
