import '../models/mind_node.dart';
import 'attachment_service.dart';

AttachmentService createPlatformAttachmentService() => WebAttachmentService();

/// 网页端附件服务：不支持读取电脑磁盘路径，提供清晰的降级提示。
class WebAttachmentService implements AttachmentService {
  @override
  bool get supportsLocalFiles => false;

  @override
  Future<List<PickedLocalFile>> pickLocalFiles() async =>
      const <PickedLocalFile>[];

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
}
