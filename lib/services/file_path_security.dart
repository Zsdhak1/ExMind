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

  /// 禁止通过桌面默认程序直接启动的可执行/脚本/宏文档/可挂载镜像扩展名（小写、无前导点）。
  static const Set<String> blockedExecutableExtensions = <String>{
    // Windows 可执行文件、脚本与启动器
    'exe',
    'bat',
    'cmd',
    'com',
    'ps1',
    'ps2',
    'ps1xml',
    'psm1',
    'psd1',
    'vbs',
    'vbe',
    'vb',
    'vbscript',
    'js',
    'jse',
    'ws',
    'wsc',
    'wsf',
    'wsh',
    'msh',
    'msh1',
    'msh2',
    'mshxml',
    'msi',
    'msp',
    'msix',
    'appx',
    'application',
    'appref-ms',
    'scr',
    'hta',
    'lnk',
    'url',
    'pif',
    'cpl',
    'reg',
    'chm',
    'msc',
    'scf',
    'sct',
    'diagcab',
    'inf',
    'ins',
    'isp',
    'gadget',
    'settingcontent-ms',
    'library-ms',
    'searchconnector-ms',
    // 含宏 Office 文档与模板
    'docm',
    'xlsm',
    'pptm',
    'dotm',
    'xltm',
    'potm',
    'xlam',
    'ppam',
    'sldm',
    // 跨平台脚本解释器与 Java 可执行包
    'jar',
    'py',
    'pyw',
    'rb',
    'pl',
    // macOS / Linux 可执行包与启动器
    'app',
    'command',
    'sh',
    'desktop',
    'workflow',
    'action',
    'terminal',
    'applescript',
    'scpt',
    'tool',
    'appimage',
    'pkg',
    // 可挂载磁盘镜像与容器
    'iso',
    'img',
    'vhd',
    'vhdx',
    'dmg',
  };

  /// 允许将远程在线文件字节落盘并调用系统应用打开的安全文档/媒体白名单。
  ///
  /// 包含常见文档与图片格式（含旧版 Office `.doc`/`.ppt`/`.xls`），
  /// 刻意排除 `.svg`（本地用浏览器以 `file://` 打开可能执行内嵌脚本）及宏文档/可执行脚本格式。
  static const Set<String> allowedOnlineOpenExtensions = <String>{
    'pdf',
    'txt',
    'md',
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'csv',
    'json',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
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

  /// 判断路径是否包含 NTFS Alternate Data Stream（ADS）后缀（如 `doc.pdf::$DATA`、`C:\file.txt:hidden`）。
  ///
  /// 始终拦截任意位置的 `::$DATA`（不区分大小写）；仅在 Windows 风格路径（含 `\` 或以盘符 `X:` 开头）下
  /// 将盘符以外路径段中的冒号视作 NTFS ADS，保留 POSIX 文件名（如 `/Users/alice/meeting 10:30.pdf`）。
  static bool hasNtfsAdsSuffix(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.toLowerCase().contains(r'::$data')) {
      return true;
    }
    final isWindowsStyle = trimmed.contains('\\') ||
        (trimmed.length >= 2 &&
            trimmed.codeUnitAt(1) == 0x3A &&
            ((trimmed.codeUnitAt(0) >= 0x41 && trimmed.codeUnitAt(0) <= 0x5A) ||
                (trimmed.codeUnitAt(0) >= 0x61 &&
                    trimmed.codeUnitAt(0) <= 0x7A)));
    if (!isWindowsStyle) {
      return false;
    }
    final normalized = trimmed.replaceAll('\\', '/');
    final segments = normalized.split('/');
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      if (seg.isEmpty) continue;
      if (i == 0 && seg.length == 2 && seg.codeUnitAt(1) == 0x3A) {
        final c = seg.codeUnitAt(0);
        final isAsciiLetter =
            (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
        if (isAsciiLetter) continue;
      }
      if (seg.contains(':')) {
        return true;
      }
    }
    return false;
  }

  /// 判断本地路径是否属于危险路径（UNC、Windows 设备路径、NUL、NTFS ADS 或可执行/脚本后缀）。
  static bool isDangerousLocalPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.contains('\x00')) return true;
    if (isBlockedUncOrDevicePath(trimmed)) return true;
    if (hasNtfsAdsSuffix(trimmed)) return true;
    if (isBlockedExecutablePath(trimmed)) return true;
    return false;
  }

  /// 校验本地读取或定位路径（预览、AI 文档读取、`revealInFolder` 等场景）：阻止空路径、NUL、UNC 及 Windows 设备路径。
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
    if (hasNtfsAdsSuffix(trimmed)) {
      return const PathValidationResult.blocked(
        '出于安全策略，已阻止包含 NTFS 备用数据流的路径',
      );
    }
    return const PathValidationResult.ok();
  }

  /// 校验桌面打开路径（`openAttachment`）：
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

  /// 对远端不可信分享导图项目 JSON 做深拷贝全量脱敏，不修改调用方原始 Map。
  ///
  /// 会剥离顶层 `nodes` 与所有 `sheets[*].nodes` 中的全部本地路径：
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
    return _sanitizeProjectJson(
      rawProjectJson,
      stripAllLocalPaths: true,
      stripSharePrivateFields: stripSharePrivateFields,
    );
  }

  /// 对本地整库 `.zip` 备份或本地 `.json` 备份导入的项目 JSON 做深拷贝安全清洗。
  ///
  /// 仅拦截并剥离危险路径（UNC、Windows 设备路径、NUL、NTFS ADS、可执行/脚本后缀）
  /// 以及 `harness.resumeCommand`，保留用户本机合法的本地文件路径与 `harness.workspacePath`。
  static Map<String, dynamic> sanitizeProjectJsonForLocalBackup(
    Map<String, dynamic> rawProjectJson,
  ) {
    return _sanitizeProjectJson(
      rawProjectJson,
      stripAllLocalPaths: false,
      stripSharePrivateFields: false,
    );
  }

  static dynamic _deepCloneJsonValue(dynamic value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _deepCloneJsonValue(entry.value),
      };
    }
    if (value is List) {
      return <dynamic>[
        for (final item in value) _deepCloneJsonValue(item),
      ];
    }
    return value;
  }

  static Map<String, dynamic> _sanitizeProjectJson(
    Map<String, dynamic> rawProjectJson, {
    required bool stripAllLocalPaths,
    required bool stripSharePrivateFields,
  }) {
    final cloned =
        _deepCloneJsonValue(rawProjectJson) as Map<String, dynamic>;
    _sanitizeNodesMap(
      cloned['nodes'],
      stripAllLocalPaths: stripAllLocalPaths,
      stripSharePrivateFields: stripSharePrivateFields,
    );
    final sheets = cloned['sheets'];
    if (sheets is List) {
      for (final sheet in sheets) {
        if (sheet is Map<String, dynamic>) {
          _sanitizeNodesMap(
            sheet['nodes'],
            stripAllLocalPaths: stripAllLocalPaths,
            stripSharePrivateFields: stripSharePrivateFields,
          );
        }
      }
    }
    return cloned;
  }

  static void _sanitizeNodesMap(
    dynamic rawNodes, {
    required bool stripAllLocalPaths,
    required bool stripSharePrivateFields,
  }) {
    if (rawNodes is! Map<String, dynamic>) return;
    for (final value in rawNodes.values) {
      if (value is! Map<String, dynamic>) continue;

      final payload = value['payload'];
      if (payload is Map<String, dynamic>) {
        if (stripAllLocalPaths) {
          payload.remove('imageLocalPath');
          payload.remove('imageManagedPath');

          final thumbKey = payload['thumbnailSourceKey'];
          if (thumbKey is String && looksLikeLocalPath(thumbKey)) {
            payload.remove('thumbnailSourceKey');
          }
        } else {
          final imgLocal = payload['imageLocalPath'];
          if (imgLocal is String && isDangerousLocalPath(imgLocal)) {
            payload.remove('imageLocalPath');
          }
          final imgManaged = payload['imageManagedPath'];
          if (imgManaged is String && isDangerousLocalPath(imgManaged)) {
            payload.remove('imageManagedPath');
          }
          final thumbKey = payload['thumbnailSourceKey'];
          if (thumbKey is String && isDangerousLocalPath(thumbKey)) {
            payload.remove('thumbnailSourceKey');
          }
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
          _sanitizeAttachmentMap(
            fileRef,
            stripAllLocalPaths: stripAllLocalPaths,
            keepWebUrl: !shouldStripFallback,
          );
        }
      }

      final attachments = value['attachments'];
      if (attachments is List) {
        for (final item in attachments) {
          if (item is Map<String, dynamic>) {
            _sanitizeAttachmentMap(
              item,
              stripAllLocalPaths: stripAllLocalPaths,
            );
          }
        }
      }

      final harness = value['harness'];
      if (harness is Map<String, dynamic>) {
        if (stripAllLocalPaths) {
          harness.remove('workspacePath');
        } else {
          final workspacePath = harness['workspacePath'];
          if (workspacePath is String && isDangerousLocalPath(workspacePath)) {
            harness.remove('workspacePath');
          }
        }
        harness.remove('resumeCommand');
      }
    }
  }

  static void _sanitizeAttachmentMap(
    Map<String, dynamic> map, {
    required bool stripAllLocalPaths,
    bool keepWebUrl = true,
  }) {
    if (stripAllLocalPaths) {
      map.remove('localPath');
    } else {
      final localPath = map['localPath'];
      if (localPath is String && isDangerousLocalPath(localPath)) {
        map.remove('localPath');
      }
    }
    if (!keepWebUrl) {
      map.remove('webFallbackUrl');
    }
    final isUrl = map['isUrl'] == true;
    if (!isUrl && map.containsKey('target')) {
      if (stripAllLocalPaths) {
        map['target'] = '';
      } else {
        final target = map['target'];
        if (target is String && isDangerousLocalPath(target)) {
          map['target'] = '';
        }
      }
    }
  }
}
