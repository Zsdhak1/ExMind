import '../models/mind_node.dart';
import 'file_path_security.dart';

/// 快速捕获附带的本地文件或图片条目（来自 Android 分享或桌面粘贴/拖入）。
class QuickCaptureAttachment {
  const QuickCaptureAttachment({
    required this.name,
    required this.path,
    this.mimeType = '',
    this.sizeBytes,
  });

  final String name;
  final String path;
  final String mimeType;
  final int? sizeBytes;

  bool get isImage {
    final mime = mimeType.toLowerCase();
    if (mime.startsWith('image/')) return true;
    final ext = FilePathSecurity.extractNormalizedExtension(
      name.isNotEmpty ? name : path,
    );
    return _imageExtensions.contains(ext);
  }

  static const Set<String> _imageExtensions = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
    'heic',
    'heif',
  };
}

/// 快速捕获分类草稿结果（用于捕获栏实时预览与落盘构建 `MindNode`）。
class QuickCaptureDraft {
  const QuickCaptureDraft({
    required this.detectedKind,
    required this.title,
    this.note = '',
    this.payload,
    this.isTask = false,
  });

  final NodeKind detectedKind;
  final String title;
  final String note;
  final NodePayload? payload;
  final bool isTask;
}

/// 快速捕获内容自动分类器：
/// 将用户输入或系统分享载荷自动识别为 `image`、`file`、`link`、`checklist`、`code` 或 `topic`，
/// 并支持用户在保存前一键覆写为指定 [NodeKind]。
abstract final class QuickCaptureClassifier {
  static final RegExp _urlPattern = RegExp(
    r'https?://[^\s<>()]+',
    caseSensitive: false,
  );
  static final RegExp _checklistLinePattern = RegExp(
    r'^\s*(?:[-*+]\s*\[([ xX])\]\s*|(?:\d+[.)]|[-*+•])\s+)(.+)$',
  );
  static final RegExp _fencedCodePattern = RegExp(
    r'^```([a-zA-Z0-9_+#.-]*)\s*\n([\s\S]*?)\n?```$',
    multiLine: false,
  );
  static final RegExp _codeHeuristicPattern = RegExp(
    r'(?:^|\n)\s*(?:import\s+|export\s+|function\s+|class\s+|const\s+|final\s+|var\s+|def\s+|fn\s+|pub\s+|return\s+|SELECT\s+|#include\s+|<\?php|=>|\{\s*$)',
  );

  /// 自动分析文本与附件，返回推荐的 [QuickCaptureDraft]。
  static QuickCaptureDraft classify(
    String rawInput, {
    List<QuickCaptureAttachment> attachments = const <QuickCaptureAttachment>[],
  }) {
    final trimmed = rawInput.trim();
    if (attachments.isNotEmpty) {
      final first = attachments.first;
      if (first.isImage) {
        return buildDraftForKind(
          NodeKind.image,
          rawInput: trimmed,
          attachments: attachments,
        );
      }
      return buildDraftForKind(
        NodeKind.file,
        rawInput: trimmed,
        attachments: attachments,
      );
    }

    if (trimmed.isEmpty) {
      return const QuickCaptureDraft(
        detectedKind: NodeKind.topic,
        title: '',
      );
    }

    // 1. 代码块检测（围栏代码或明显的多行代码语法）
    if (_looksLikeCode(trimmed)) {
      return buildDraftForKind(NodeKind.code, rawInput: trimmed);
    }

    // 2. 清单检测（Markdown checkbox 或 >=2 行无序/有序列表）
    if (_looksLikeChecklist(trimmed)) {
      return buildDraftForKind(NodeKind.checklist, rawInput: trimmed);
    }

    // 3. 链接检测（包含 http/https URL）
    final urlMatch = _urlPattern.firstMatch(trimmed);
    if (urlMatch != null) {
      final url = _trimTrailingPunctuation(urlMatch.group(0)!);
      final uri = Uri.tryParse(url);
      if (uri != null && uri.hasAuthority) {
        final ext = FilePathSecurity.extractNormalizedExtension(uri.path);
        if (QuickCaptureAttachment._imageExtensions.contains(ext) &&
            trimmed == url) {
          return QuickCaptureDraft(
            detectedKind: NodeKind.image,
            title: _fallbackTitleFromUrl(uri),
            payload: NodePayload(imageWebUrl: url),
          );
        }
        return buildDraftForKind(NodeKind.link, rawInput: trimmed);
      }
    }

    return buildDraftForKind(NodeKind.topic, rawInput: trimmed);
  }

  /// 按指定 [kind] 构建结构化草稿（用于自动识别结果或用户一键切换类型）。
  static QuickCaptureDraft buildDraftForKind(
    NodeKind kind, {
    required String rawInput,
    List<QuickCaptureAttachment> attachments = const <QuickCaptureAttachment>[],
  }) {
    final trimmed = rawInput.trim();
    switch (kind) {
      case NodeKind.image:
        final firstImg = attachments.where((a) => a.isImage).firstOrNull ??
            attachments.firstOrNull;
        if (firstImg != null) {
          final safeName = firstImg.name.trim().isNotEmpty
              ? firstImg.name.trim()
              : '捕获图片';
          final title = trimmed.isNotEmpty ? _firstLine(trimmed) : safeName;
          return QuickCaptureDraft(
            detectedKind: NodeKind.image,
            title: title,
            note: trimmed.contains('\n') ? trimmed : '',
            payload: NodePayload(
              imageLocalPath: firstImg.path,
              imageManagedPath: firstImg.path,
              fileSizeBytes: firstImg.sizeBytes,
            ),
          );
        }
        final urlMatch = _urlPattern.firstMatch(trimmed);
        final url = urlMatch == null
            ? null
            : _trimTrailingPunctuation(urlMatch.group(0)!);
        return QuickCaptureDraft(
          detectedKind: NodeKind.image,
          title: trimmed.isEmpty ? '图片捕获' : _firstLine(trimmed),
          payload: NodePayload(imageWebUrl: url),
        );

      case NodeKind.file:
        final firstFile = attachments.firstOrNull;
        if (firstFile != null) {
          final safeName = firstFile.name.trim().isNotEmpty
              ? firstFile.name.trim()
              : '捕获文件';
          final title = trimmed.isNotEmpty ? _firstLine(trimmed) : safeName;
          return QuickCaptureDraft(
            detectedKind: NodeKind.file,
            title: title,
            note: trimmed.contains('\n') ? trimmed : '',
            payload: NodePayload(
              fileRef: AttachmentRef(
                id: 'att_${DateTime.now().microsecondsSinceEpoch}',
                name: safeName,
                localPath: firstFile.path,
                mimeType:
                    firstFile.mimeType.isEmpty ? null : firstFile.mimeType,
              ),
              fileSizeBytes: firstFile.sizeBytes,
            ),
          );
        }
        return QuickCaptureDraft(
          detectedKind: NodeKind.file,
          title: trimmed.isEmpty ? '文件捕获' : _firstLine(trimmed),
          payload: NodePayload(),
        );

      case NodeKind.link:
        final match = _urlPattern.firstMatch(trimmed);
        final url = match == null
            ? trimmed
            : _trimTrailingPunctuation(match.group(0)!);
        final uri = Uri.tryParse(url);
        final domain = uri?.host ?? '';
        final remainder = match == null
            ? ''
            : trimmed
                .replaceFirst(match.group(0)!, '')
                .replaceAll(RegExp(r'^[\s—–\-:|]+|[\s—–\-:|]+$'), '')
                .trim();
        final title = remainder.isNotEmpty
            ? _firstLine(remainder)
            : (uri != null && uri.hasAuthority
                ? _fallbackTitleFromUrl(uri)
                : _firstLine(trimmed));
        return QuickCaptureDraft(
          detectedKind: NodeKind.link,
          title: title.isEmpty ? '网页书签' : title,
          note: remainder.contains('\n') ? remainder : '',
          payload: NodePayload(
            linkUrl: url,
            linkDomain: domain.isEmpty ? null : domain,
            linkDescription: remainder.isEmpty ? null : remainder,
          ),
        );

      case NodeKind.checklist:
        final lines = trimmed
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final items = <NodeChecklistItem>[];
        String? heading;
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          final m = _checklistLinePattern.firstMatch(line);
          if (m != null) {
            final checkMark = (m.group(1) ?? '').toLowerCase();
            final text = (m.group(2) ?? '').trim();
            if (text.isNotEmpty) {
              items.add(
                NodeChecklistItem(
                  id: 'chk_${i + 1}',
                  text: text,
                  isDone: checkMark == 'x',
                ),
              );
            }
          } else if (i == 0 && lines.length > 1) {
            heading = line;
          } else {
            items.add(
              NodeChecklistItem(
                id: 'chk_${i + 1}',
                text: line,
                isDone: false,
              ),
            );
          }
        }
        if (items.isEmpty && trimmed.isNotEmpty) {
          items.add(
            NodeChecklistItem(id: 'chk_1', text: trimmed, isDone: false),
          );
        }
        final title = heading ??
            (items.isNotEmpty ? items.first.text : '快速清单');
        return QuickCaptureDraft(
          detectedKind: NodeKind.checklist,
          title: title,
          isTask: true,
          payload: NodePayload(checklistItems: items),
        );

      case NodeKind.code:
        String language = 'text';
        String codeBody = trimmed;
        final fenced = _fencedCodePattern.firstMatch(trimmed);
        if (fenced != null) {
          final lang = (fenced.group(1) ?? '').trim();
          if (lang.isNotEmpty) language = lang;
          codeBody = (fenced.group(2) ?? '').trim();
        } else {
          language = _guessCodeLanguage(trimmed);
        }
        final firstNonEmpty = codeBody
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .firstWhere((e) => e.isNotEmpty, orElse: () => '代码片段');
        final title = firstNonEmpty.length > 60
            ? '${firstNonEmpty.substring(0, 57)}...'
            : firstNonEmpty;
        return QuickCaptureDraft(
          detectedKind: NodeKind.code,
          title: title,
          payload: NodePayload(
            codeLanguage: language,
            codeContent: codeBody,
          ),
        );

      case NodeKind.topic:
      case NodeKind.metric:
      case NodeKind.callout:
        final lines = trimmed.split(RegExp(r'\r?\n'));
        final title = lines.isNotEmpty ? lines.first.trim() : '';
        final note = lines.length > 1
            ? lines.sublist(1).join('\n').trim()
            : '';
        return QuickCaptureDraft(
          detectedKind: kind,
          title: title,
          note: note,
          payload: kind == NodeKind.topic ? null : NodePayload(),
        );
    }
  }

  /// 构建可直接写入收集箱的 [MindNode]。
  static MindNode buildInboxNode({
    required String id,
    required String parentId,
    required String rawInput,
    NodeKind? overrideKind,
    String source = 'workbench',
    List<QuickCaptureAttachment> attachments = const <QuickCaptureAttachment>[],
    DateTime? capturedAt,
  }) {
    final now = (capturedAt ?? DateTime.now()).toUtc();
    final draft = overrideKind != null
        ? buildDraftForKind(
            overrideKind,
            rawInput: rawInput,
            attachments: attachments,
          )
        : classify(rawInput, attachments: attachments);

    final extraAttachments = attachments.length > 1
        ? attachments
            .skip(1)
            .map(
              (a) => AttachmentRef(
                id: 'att_${now.microsecondsSinceEpoch}_${a.name.hashCode.abs()}',
                name: a.name,
                localPath: a.path,
                mimeType: a.mimeType.isEmpty ? null : a.mimeType,
              ),
            )
            .toList(growable: false)
        : const <AttachmentRef>[];

    return MindNode(
      id: id,
      parentId: parentId,
      title: draft.title.trim().isEmpty ? '未命名捕获' : draft.title.trim(),
      kind: draft.detectedKind,
      payload: draft.payload,
      isTask: draft.isTask,
      note: draft.note,
      attachments: extraAttachments,
      createdAt: now,
      updatedAt: now,
      customProps: <String, String>{
        'captureSource': source,
        'capturedAt': now.toIso8601String(),
      },
    );
  }

  static bool _looksLikeCode(String text) {
    if (_fencedCodePattern.hasMatch(text)) return true;
    final lines = text.split(RegExp(r'\r?\n'));
    if (lines.length < 2) return false;
    var signals = 0;
    if (_codeHeuristicPattern.hasMatch(text)) signals += 2;
    if (text.contains('{') && text.contains('}')) signals++;
    if (text.contains(';') && lines.length >= 2) signals++;
    if (lines.any((l) => l.startsWith('  ') || l.startsWith('\t'))) signals++;
    return signals >= 3;
  }

  static bool _looksLikeChecklist(String text) {
    final lines = text
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) return false;
    final hasExplicitCheckbox = lines.any(
      (l) => RegExp(r'^[-*+]\s*\[[ xX]\]\s+').hasMatch(l),
    );
    if (hasExplicitCheckbox) return true;
    if (lines.length < 2) return false;
    final matched =
        lines.where((l) => _checklistLinePattern.hasMatch(l)).length;
    return matched >= 2;
  }

  static String _guessCodeLanguage(String code) {
    if (code.contains('package:') ||
        code.contains('Widget build(') ||
        code.contains('final ')) {
      return 'dart';
    }
    if (code.contains('def ') || code.contains('import ') && code.contains(':')) {
      return 'python';
    }
    if (code.contains('#include') || code.contains('std::')) {
      return 'cpp';
    }
    if (code.contains('function ') || code.contains('const ')) {
      return 'javascript';
    }
    return 'text';
  }

  static String _trimTrailingPunctuation(String raw) {
    var end = raw.length;
    while (end > 0) {
      final ch = raw[end - 1];
      if (ch == '.' || ch == ',' || ch == ';' || ch == ')' || ch == ']') {
        end--;
      } else {
        break;
      }
    }
    return raw.substring(0, end);
  }

  static String _fallbackTitleFromUrl(Uri uri) {
    final host = uri.host.replaceFirst(RegExp(r'^www\.'), '');
    final segments = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    if (segments.isEmpty) return host.isEmpty ? uri.toString() : host;
    final last = Uri.decodeComponent(segments.last)
        .replaceAll(RegExp(r'[-_]+'), ' ')
        .trim();
    if (last.isEmpty) return host;
    return '$host · $last';
  }

  static String _firstLine(String value) {
    final idx = value.indexOf('\n');
    return (idx < 0 ? value : value.substring(0, idx)).trim();
  }
}
