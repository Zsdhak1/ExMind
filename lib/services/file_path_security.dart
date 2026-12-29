import 'dart:convert';

/// 本地路径与文件类型校验结果。
class PathValidationResult {
  const PathValidationResult.ok()
      : isAllowed = true,
        reason = null;

  const PathValidationResult.blocked(this.reason) : isAllowed = false;

  final bool isAllowed;
  final String? reason;
}

/// 跨平台文件路径安全校验与不可信导图 JSON 接收侧脱敏工具。
///
/// 不依赖 `dart:io`，可在桌面端、移动端与 Web 端统一复用。
abstract final class FilePathSecurity {
  static final RegExp _windowsDrivePrefix = RegExp(r'^[A-Za-z]:[\\/]');
  static final RegExp _controlAndInvalidFileNameChars =
      RegExp(r'[\x00-\x1F\x7F<>:"/\\|?*]+');

  /// 禁止通过桌面默认程序直接启动或定位的可执行/脚本扩展名（小写、无前导点）。
  static const Set<String> blockedExecutableExtensions = <String>{
    'exe',
    'bat',
    'cmd',
    'com',
    'ps1',
    'vbs',
    'vbe',
    'js',
    'jse',
    'wsf',
    'wsh',
    'msi',
    'msp',
    'scr',
    'hta',
    'lnk',
    'pif',
    'cpl',
    'reg',
    'jar',
    'app',
    'command',
    'sh',
    'desktop',
  };

  /// 允许将远程在线文件字节落盘并调用系统应用打开的安全文档/媒体白名单。
  static const Set<String> allowedOnlineOpenExtensions = <String>{
    'pdf',
    'txt',
    'md',
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'svg',
    'csv',
    'json',
    'docx',
    'xlsx',
    'pptx',
  };

  /// 允许进入本机 Office COM / LibreOffice 无头转 PDF 流程的扩展名白名单。
  static const Set<String> allowedOfficeConversionExtensions = <String>{
    'doc',
    'docx',
    'ppt',
    'pptx',
    'ppsx',
  };

  /// 判断路径是否为 UNC 网络共享路径（`\\...`、`//...`）或 Windows 设备路径（`\\?\`、`\\.\` 等）。
  static bool isBlockedUncOrDevicePath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.contains('\x00')) return true;
    if (trimmed.startsWith(r'\\') ||
        trimmed.startsWith('//') ||
        trimmed.startsWith(r'\/') ||
        trimmed.startsWith(r'/\')) {
      return true;
    }
    return false;
  }

  /// 提取规范化扩展名（不含前导点，小写）。
  ///
  /// 会先取路径末段文件名，去除 Windows 会隐式忽略的尾部点号与空白字符，
  /// 并兼容处理 NTFS ADS（如 `evil.cmd::$DATA`）。
  static String extractNormalizedExtension(String pathOrFileName) {
    final trimmed = pathOrFileName.trim();
    if (trimmed.isEmpty) return '';

    final normalized = trimmed.replaceAll('\\', '/');
    final slashIdx = normalized.lastIndexOf('/');
    var baseName =
        slashIdx >= 0 ? normalized.substring(slashIdx + 1) : normalized;

    // 剥离 NTFS Alternate Data Stream 后缀（如 payload.exe::$DATA）
    final colonIdx = baseName.indexOf(':');
    if (colonIdx > 0) {
      baseName = baseName.substring(0, colonIdx);
    }

    baseName = stripTrailingDotsAndWhitespace(baseName);
    if (baseName.isEmpty) return '';

    final dotIdx = baseName.lastIndexOf('.');
    if (dotIdx <= 0 || dotIdx >= baseName.length - 1) return '';
    return baseName.substring(dotIdx + 1).toLowerCase();
  }

  /// 循环去除字符串尾部的空白与点号（防止 Windows 忽略尾部 `.` 与空格绕过扩展名检查）。
  static String stripTrailingDotsAndWhitespace(String value) {
    var end = value.length;
    while (end > 0) {
      final code = value.codeUnitAt(end - 1);
      final isDot = code == 0x2E; // '.'
      final isSpace = code == 0x20 ||
          code == 0x09 ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x0B ||
          code == 0x0C;
      if (!isDot && !isSpace) break;
      end--;
    }
    return value.substring(0, end).trimLeft();
  }

  /// 判断路径或文件名是否命中禁止启动的可执行/脚本扩展名黑名单。
  static bool isBlockedExecutablePath(String pathOrFileName) {
    final ext = extractNormalizedExtension(pathOrFileName);
    if (ext.isEmpty) return false;
    return blockedExecutableExtensions.contains(ext);
  }

  /// 判断文件名是否命中在线文件落盘打开的安全文档/媒体扩展名白名单。
  static bool isAllowedOnlineOpenExtension(String fileName) {
    final ext = extractNormalizedExtension(fileName);
    if (ext.isEmpty) return false;
    return allowedOnlineOpenExtensions.contains(ext);
  }

  /// 判断路径是否命中 Office 自动转 PDF 允许的扩展名白名单。
  static bool isAllowedOfficeConversionExtension(String pathOrFileName) {
    final ext = extractNormalizedExtension(pathOrFileName);
    if (ext.isEmpty) return false;
    return allowedOfficeConversionExtensions.contains(ext);
  }

  /// 清洗用于临时落盘的在线文件名（移除路径分隔符、控制字符及尾部点号/空格）。
  static String sanitizeOnlineOpenFileName(String rawFileName) {
    final cleaned = rawFileName
        .replaceAll(_controlAndInvalidFileNameChars, '_')
        .trim();
    return stripTrailingDotsAndWhitespace(cleaned);
  }

  /// 校验本地读取路径（预览、AI 文档读取等场景）：阻止空路径、NUL、UNC 及 Windows 设备路径。
  static PathValidationResult validateLocalPathForRead(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) {
      return const PathValidationResult.blocked('文件路径为空');
    }
    if (trimmed.contains('\x00')) {
      return const PathValidationResult.blocked('出于安全策略，已阻止包含非法控制字符的路径');
    }
    if (isBlockedUncOrDevicePath(trimmed)) {
      return const PathValidationResult.blocked('出于安全策略，已阻止访问网络共享或设备路径');
    }
    return const PathValidationResult.ok();
  }

  /// 校验桌面打开或定位路径（`openAttachment` / `revealInFolder`）：
  /// 阻止 UNC、Windows 设备路径以及所有可执行/脚本扩展名。
  static PathValidationResult validateLocalPathForOpen(String rawPath) {
    final readCheck = validateLocalPathForRead(rawPath);
    if (!readCheck.isAllowed) return readCheck;

    final ext = extractNormalizedExtension(rawPath);
    if (ext.isNotEmpty && blockedExecutableExtensions.contains(ext)) {
      return PathValidationResult.blocked(
        '出于安全策略，已阻止直接打开可执行或脚本文件（.$ext）',
      );
    }
    return const PathValidationResult.ok();
  }

  /// 判断字符串是否像本地磁盘或网络共享路径（用于脱敏 `thumbnailSourceKey` 等键）。
  static bool looksLikeLocalPath(String value) {
    return value.contains('/') ||
        value.contains('\\') ||
        _windowsDrivePrefix.hasMatch(value) ||
        isBlockedUncOrDevicePath(value);
  }

  /// 对不可信或外部导入的导图项目 JSON 做深拷贝脱敏，不修改调用方原始 Map。
  ///
  /// 会清理顶层 `nodes` 与所有 `sheets[*].nodes` 中的：
  /// - `payload.imageLocalPath`、`payload.imageManagedPath`
  /// - 疑似本地/UNC 路径的 `payload.thumbnailSourceKey`
  /// - `payload.fileRef.localPath`、`attachments[*].localPath` 及非 URL 附件的 `target`
  /// - `harness.workspacePath`、`harness.resumeCommand`
  ///
  /// 当 [stripSharePrivateFields] 为 `true`（临时分享发送/接收）时，还会剥离
  /// `remoteRepoPath`、`remoteFileSha`、`remoteContentHash` 及未开启
  /// `onlineViewable` 的在线文件直链字段。
  static Map<String, dynamic> sanitizeProjectJsonForUntrustedInput(
    Map<String, dynamic> rawProjectJson, {
    bool stripSharePrivateFields = false,
  }) {
    final cloned =
        jsonDecode(jsonEncode(rawProjectJson)) as Map<String, dynamic>;
    _sanitizeNodesMap(
      cloned['nodes'],
      stripSharePrivateFields: stripSharePrivateFields,
    );
    final sheets = cloned['sheets'];
    if (sheets is List) {
      for (final sheet in sheets) {
        if (sheet is Map<String, dynamic>) {
          _sanitizeNodesMap(
            sheet['nodes'],
            stripSharePrivateFields: stripSharePrivateFields,
          );
        }
      }
    }
    return cloned;
  }

  static void _sanitizeNodesMap(
    dynamic rawNodes, {
    required bool stripSharePrivateFields,
  }) {
    if (rawNodes is! Map<String, dynamic>) return;
    for (final value in rawNodes.values) {
      if (value is! Map<String, dynamic>) continue;

      final payload = value['payload'];
      if (payload is Map<String, dynamic>) {
        payload.remove('imageLocalPath');
        payload.remove('imageManagedPath');

        final thumbKey = payload['thumbnailSourceKey'];
        if (thumbKey is String && looksLikeLocalPath(thumbKey)) {
          payload.remove('thumbnailSourceKey');
        }

        String? strippedOnlineUrl;
        String? strippedDownloadUrl;
        final isOnlineViewable = payload['onlineViewable'] == true;
        if (stripSharePrivateFields) {
          payload.remove('remoteRepoPath');
          payload.remove('remoteFileSha');
          payload.remove('remoteContentHash');
          if (!isOnlineViewable) {
            strippedOnlineUrl = payload['onlineViewUrl']?.toString().trim();
            strippedDownloadUrl =
                payload['onlineDownloadUrl']?.toString().trim();
            payload.remove('onlineViewUrl');
            payload.remove('onlineDownloadUrl');
            payload.remove('remoteFileId');
            payload.remove('onlineUploadedAt');
          }
        }

        final fileRef = payload['fileRef'];
        if (fileRef is Map<String, dynamic>) {
          final fallback = fileRef['webFallbackUrl']?.toString().trim();
          final shouldStripFallback = stripSharePrivateFields &&
              !isOnlineViewable &&
              fallback != null &&
              fallback.isNotEmpty &&
              ((strippedOnlineUrl != null && fallback == strippedOnlineUrl) ||
                  (strippedDownloadUrl != null &&
                      fallback == strippedDownloadUrl) ||
                  fallback.contains('/api/share/files/'));
          _sanitizeAttachmentMap(fileRef, keepWebUrl: !shouldStripFallback);
        }
      }

      final attachments = value['attachments'];
      if (attachments is List) {
        for (final item in attachments) {
          if (item is Map<String, dynamic>) {
            _sanitizeAttachmentMap(item);
          }
        }
      }

      final harness = value['harness'];
      if (harness is Map<String, dynamic>) {
        harness.remove('workspacePath');
        harness.remove('resumeCommand');
      }
    }
  }

  static void _sanitizeAttachmentMap(
    Map<String, dynamic> map, {
    bool keepWebUrl = true,
  }) {
    map.remove('localPath');
    if (!keepWebUrl) {
      map.remove('webFallbackUrl');
    }
    final isUrl = map['isUrl'] == true;
    if (!isUrl && map.containsKey('target')) {
      map['target'] = '';
    }
  }
}
