import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/ai_config.dart';
import '../models/node_chat.dart';

/// 内置 AI 服务抽象：支持真实 HTTP 调用与测试用替身注入。
abstract class AiService {
  /// 测试当前配置的连通性与响应耗时，成功返回可读提示文本。
  Future<String> testConnection(AiConfig config);

  /// 根据一句话描述生成多级思维导图框架草稿。
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  });

  /// 结合节点上下文，将选中节点拆解为可执行子任务列表。
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  });

  /// 围绕单个节点上下文进行多轮对话。
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  });

  /// 基于跨项目核心交付物清单生成结构化 STAR 总结或复盘汇报（Markdown）。
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  });

  /// 释放底层网络客户端等资源。
  void close();
}

/// 基于 OpenAI 兼容协议（Chat Completions）的跨平台 HTTP 实现（Windows 与 Web 通用）。
class HttpAiService implements AiService {
  HttpAiService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  @override
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  static Uri resolveCompletionsUri(String rawBaseUrl) {
    var trimmed = rawBaseUrl.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isEmpty) {
      throw const AiServiceException('请先在设置中填写 AI 接口地址（Base URL）');
    }
    final endpoint = trimmed.endsWith('/chat/completions')
        ? trimmed
        : '$trimmed/chat/completions';
    final uri = Uri.tryParse(endpoint);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw AiServiceException('接口地址格式不正确：$rawBaseUrl');
    }
    return uri;
  }

  Future<String> _requestChatCompletion(
    AiConfig config, {
    required List<Map<String, String>> messages,
    double? temperature,
    int? maxTokens,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (!config.isConfigured) {
      throw const AiServiceException('请先在“外观与设置 → AI 模型配置”中填写接口密钥与模型名称');
    }

    final uri = resolveCompletionsUri(config.baseUrl);
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=UTF-8',
      'Accept': 'application/json',
      if (config.apiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${config.apiKey.trim()}',
    };
    final body = <String, dynamic>{
      'model': config.model.trim(),
      'messages': messages,
      'temperature': temperature ?? config.temperature,
      'max_tokens': ?maxTokens,
    };

    http.Response response;
    try {
      response = await _client
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(timeout);
    } on TimeoutException {
      throw const AiServiceException('AI 接口响应超时，请检查网络或模型负载后重试');
    } catch (e) {
      throw AiServiceException('无法连接到 AI 接口：$e');
    }

    // 显式按 UTF-8 解码，防止部分中转接口未声明 charset=utf-8 导致中文乱码
    final rawText = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final serverMessage = _extractErrorMessage(rawText);
      final hint = switch (response.statusCode) {
        401 => '接口密钥无效或已过期（401）',
        403 => '当前密钥没有该模型的访问权限（403）',
        404 => '接口路径或模型名称不存在（404）',
        429 => '请求过于频繁或额度不足（429）',
        >= 500 => 'AI 服务端暂时不可用（${response.statusCode}）',
        _ => 'AI 请求失败（HTTP ${response.statusCode}）',
      };
      throw AiServiceException(
        serverMessage.isEmpty ? hint : '$hint：$serverMessage',
        statusCode: response.statusCode,
      );
    }

    try {
      final decoded = jsonDecode(rawText) as Map<String, dynamic>;
      final choices = decoded['choices'] as List<dynamic>? ?? const <dynamic>[];
      if (choices.isEmpty) {
        throw const AiServiceException('AI 返回结果为空，请稍后重试');
      }
      final first = choices.first as Map<String, dynamic>;
      final message = first['message'] as Map<String, dynamic>?;
      final content = message?['content'];
      if (content is String && content.trim().isNotEmpty) {
        return content.trim();
      }
      throw const AiServiceException('AI 未返回有效文本内容');
    } on AiServiceException {
      rethrow;
    } catch (e) {
      throw AiServiceException('解析 AI 返回数据失败：$e');
    }
  }

  static String _extractErrorMessage(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] != null) {
          return err['message'].toString().trim();
        }
        if (decoded['message'] != null) {
          return decoded['message'].toString().trim();
        }
      }
    } catch (_) {
      // 忽略非 JSON 错误体
    }
    return raw.length > 120 ? '${raw.substring(0, 120)}...' : raw.trim();
  }

  @override
  Future<String> testConnection(AiConfig config) async {
    final watch = Stopwatch()..start();
    await _requestChatCompletion(
      config,
      messages: const <Map<String, String>>[
        <String, String>{
          'role': 'user',
          'content': '请仅回复 OK',
        },
      ],
      temperature: 0,
      maxTokens: 16,
      timeout: const Duration(seconds: 20),
    );
    watch.stop();
    return '连接成功（${config.model.trim()}，耗时 ${watch.elapsedMilliseconds}ms）';
  }

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async {
    final cleaned = prompt.trim();
    if (cleaned.isEmpty) {
      throw const AiServiceException('请先输入你想规划的项目或主题描述');
    }

    final raw = await _requestChatCompletion(
      config,
      messages: <Map<String, String>>[
        const <String, String>{
          'role': 'system',
          'content': '你是专业的项目管理与思维导图架构师。请根据用户的一句话目标，输出结构清晰、可直接落地的 3 层中文思维导图 JSON。'
              '严格输出纯 JSON 对象，不要包含额外解释文字，结构如下：\n'
              '{"title":"中心主题","note":"一句话定位","children":[{"title":"阶段或模块","isTask":false,"children":[{"title":"具体可执行动作","isTask":true,"note":"关键交付标准"}]}]}\n'
              '要求：一级分支 3~5 个，每个一级分支下 2~4 个二级叶子任务（isTask 为 true），标题简明有力（不超过 18 字）。',
        },
        <String, String>{
          'role': 'user',
          'content': '请为以下项目/目标生成思维导图框架：\n$cleaned',
        },
      ],
      temperature: config.temperature,
      maxTokens: 1800,
    );

    return parseAiOutlineDraft(
      raw,
      fallbackTitle: cleaned.length > 20 ? cleaned.substring(0, 20) : cleaned,
    );
  }

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async {
    final extra = (instruction ?? '').trim();
    final raw = await _requestChatCompletion(
      config,
      messages: <Map<String, String>>[
        const <String, String>{
          'role': 'system',
          'content': '你是高效的项目管理拆解助手。请结合给定思维导图上下文，将目标节点拆解为 3~6 个具体、可执行、无重复的子任务。'
              '严格输出纯 JSON 对象，不要附加解释，结构如下：\n'
              '{"tasks":[{"title":"可执行子任务标题","isTask":true,"note":"简短验收标准或执行提示","children":[]}]}\n'
              '标题简洁明确（不超过 20 字），避免与已有子节点重复。',
        },
        <String, String>{
          'role': 'user',
          'content': '【导图上下文】\n$contextSummary\n\n'
              '【待拆解节点】$nodeTitle'
              '${extra.isEmpty ? '' : '\n【额外要求】$extra'}',
        },
      ],
      temperature: config.temperature,
      maxTokens: 1200,
    );

    final tasks = parseAiDecomposeList(raw);
    if (tasks.isEmpty) {
      throw const AiServiceException('未能从 AI 回复中解析出可添加的子任务，请重试');
    }
    return tasks;
  }

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) async {
    final cleaned = userMessage.trim();
    if (cleaned.isEmpty) {
      throw const AiServiceException('请输入想讨论的问题');
    }

    // 控制历史窗口长度，避免长对话超出上下文上限
    final recentHistory = history.length > 12
        ? history.sublist(history.length - 12)
        : history;

    final messages = <Map<String, String>>[
      <String, String>{
        'role': 'system',
        'content': '你是 ExMind 思维导图内置的项目协作助手，正围绕用户当前选中的节点展开讨论。'
            '请结合下面的节点上下文给出务实、结构化、可直接落地的中文建议；'
            '当提供行动清单或拆解方案时，优先使用清晰的 Markdown 列表（`- 条目`），方便用户一键转为子节点。\n\n'
            '【当前节点上下文】\n$contextSummary',
      },
      for (final msg in recentHistory)
        if (msg.role == 'user' || msg.role == 'assistant')
          <String, String>{
            'role': msg.role,
            'content': msg.content,
          },
      <String, String>{
        'role': 'user',
        'content': cleaned,
      },
    ];

    return _requestChatCompletion(
      config,
      messages: messages,
      temperature: config.temperature,
      maxTokens: 1500,
    );
  }

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async {
    final cleaned = deliverablesContext.trim();
    if (cleaned.isEmpty) {
      throw const AiServiceException('请至少选择 1 个核心交付物后再生成总结');
    }
    final focus = (customFocus ?? '').trim();

    final messages = <Map<String, String>>[
      const <String, String>{
        'role': 'system',
        'content': '你是资深技术项目管理与职业复盘顾问。请根据用户提供的跨项目核心交付物清单（含节点标题、自定义键值指标、备注与附件证据），'
            '输出逻辑清晰、事实忠实、避免空话的中文 Markdown 总结。\n'
            '要求：\n'
            '1. 按「核心亮点总览」+ 逐条 STAR 结构（**S 背景 / T 目标 / A 关键行动 / R 量化结果与交付物**）组织；\n'
            '2. 充分保留用户自定义属性里的真实数据、技术栈与指标，绝不捏造不存在的数字；\n'
            '3. 如果提供了多个项目，按项目或主题归类，适合直接粘贴到简历、周/月报或结项文档。',
      },
      <String, String>{
        'role': 'user',
        'content': '【目标风格】$styleLabel'
            '${focus.isEmpty ? '' : '\n【额外侧重点】$focus'}\n\n'
            '【选中的核心交付物清单】\n$cleaned',
      },
    ];

    return _requestChatCompletion(
      config,
      messages: messages,
      temperature: config.temperature,
      maxTokens: 2200,
    );
  }
}

/// 从可能包含 ```json 代码块或前后说明文本的 AI 输出中提取最外层 JSON 片段。
String? extractJsonSnippet(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final fenceMatch = RegExp(
    r'```(?:json)?\s*([\s\S]*?)```',
    caseSensitive: false,
  ).firstMatch(trimmed);
  final candidate = (fenceMatch?.group(1) ?? trimmed).trim();

  final firstObj = candidate.indexOf('{');
  final firstArr = candidate.indexOf('[');
  int start;
  String openChar;
  String closeChar;
  if (firstObj == -1 && firstArr == -1) return null;
  if (firstObj != -1 && (firstArr == -1 || firstObj < firstArr)) {
    start = firstObj;
    openChar = '{';
    closeChar = '}';
  } else {
    start = firstArr;
    openChar = '[';
    closeChar = ']';
  }

  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < candidate.length; i++) {
    final ch = candidate[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == openChar) {
      depth++;
    } else if (ch == closeChar) {
      depth--;
      if (depth == 0) {
        return candidate.substring(start, i + 1);
      }
    }
  }
  return null;
}

/// 解析一句话生成的整图草稿：优先解析 JSON，失败时优雅降级解析 Markdown 缩进大纲。
AiDraftNode parseAiOutlineDraft(
  String raw, {
  required String fallbackTitle,
}) {
  final snippet = extractJsonSnippet(raw);
  if (snippet != null) {
    try {
      final decoded = jsonDecode(snippet);
      if (decoded is Map<String, dynamic>) {
        final draft = AiDraftNode.fromJson(decoded);
        if (draft.title.isNotEmpty) {
          return draft;
        }
        if (draft.children.isNotEmpty) {
          return AiDraftNode(
            title: fallbackTitle,
            note: draft.note,
            children: draft.children,
          );
        }
      } else if (decoded is List) {
        final children = decoded
            .whereType<Map<String, dynamic>>()
            .map((e) => AiDraftNode.fromJson(e))
            .where((e) => e.title.isNotEmpty)
            .toList();
        if (children.isNotEmpty) {
          return AiDraftNode(title: fallbackTitle, children: children);
        }
      }
    } catch (_) {
      // 降级到 Markdown 列表解析
    }
  }

  final fallbackChildren = extractChildDraftsFromReply(raw, defaultIsTask: true);
  if (fallbackChildren.isEmpty) {
    throw const AiServiceException('未能解析出有效的导图大纲，请重新生成或补充更具体的描述');
  }
  return AiDraftNode(
    title: fallbackTitle,
    children: fallbackChildren,
  );
}

/// 解析 AI 拆解返回的任务列表：优先解析 JSON，失败时降级解析 Markdown 列表。
List<AiDraftNode> parseAiDecomposeList(String raw) {
  final snippet = extractJsonSnippet(raw);
  if (snippet != null) {
    try {
      final decoded = jsonDecode(snippet);
      List<dynamic>? list;
      if (decoded is List) {
        list = decoded;
      } else if (decoded is Map<String, dynamic>) {
        final candidate =
            decoded['tasks'] ?? decoded['children'] ?? decoded['items'];
        if (candidate is List) {
          list = candidate;
        }
      }
      if (list != null) {
        final results = <AiDraftNode>[];
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            final node = AiDraftNode.fromJson(item, defaultIsTask: true);
            if (node.title.isNotEmpty) results.add(node);
          } else if (item is String && item.trim().isNotEmpty) {
            results.add(AiDraftNode(title: item.trim(), isTask: true));
          }
        }
        if (results.isNotEmpty) return results;
      }
    } catch (_) {
      // 降级到 Markdown 列表解析
    }
  }
  return extractChildDraftsFromReply(raw, defaultIsTask: true);
}

/// 从任意自然语言/Markdown AI 回复中提取可转为子节点的条目（支持缩进层级与任务项）。
List<AiDraftNode> extractChildDraftsFromReply(
  String markdownReply, {
  bool defaultIsTask = false,
}) {
  final lines = markdownReply.replaceAll('\r\n', '\n').split('\n');
  final bulletPattern = RegExp(
    r'^(\s*)(?:[-*+•]|\d+[.)、])\s+(?:\[([ xX])\]\s+)?(.+)$',
  );
  final headingPattern = RegExp(r'^(#{1,6})\s+(.+)$');

  final entries = <({int level, String title, bool isTask})>[];
  var inCodeBlock = false;

  for (final rawLine in lines) {
    final trimmed = rawLine.trim();
    if (trimmed.startsWith('```')) {
      inCodeBlock = !inCodeBlock;
      continue;
    }
    if (inCodeBlock || trimmed.isEmpty) continue;

    final bullet = bulletPattern.firstMatch(rawLine);
    if (bullet != null) {
      final indent = bullet.group(1)!.replaceAll('\t', '  ').length;
      final hasCheckbox = bullet.group(2) != null;
      final cleaned = _cleanExtractedTitle(bullet.group(3)!);
      if (cleaned.isNotEmpty) {
        entries.add((
          level: (indent ~/ 2) + 1,
          title: cleaned,
          isTask: hasCheckbox || defaultIsTask,
        ));
      }
      continue;
    }

    final heading = headingPattern.firstMatch(trimmed);
    if (heading != null) {
      final cleaned = _cleanExtractedTitle(heading.group(2)!);
      if (cleaned.isNotEmpty) {
        entries.add((
          level: 0,
          title: cleaned,
          isTask: false,
        ));
      }
    }
  }

  if (entries.isEmpty) {
    // 无明显列表格式时，按非空段落拆成若干简洁节点（最多 6 条）
    final paragraphs = lines
        .map((line) => _cleanExtractedTitle(line))
        .where((line) => line.isNotEmpty && !line.startsWith('```'))
        .take(6)
        .toList();
    return paragraphs
        .map((text) => AiDraftNode(title: text, isTask: defaultIsTask))
        .toList();
  }

  return _buildHierarchyFromLevels(entries);
}

/// 判断剪贴板外部文本是否需要弹出「按原文粘贴 / 自动分段粘贴」选择框。
bool shouldPromptMarkdownPasteChoice(String rawText) {
  final normalized = rawText.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return false;
  final nonEmptyLines = normalized
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (nonEmptyLines.length > 1) return true;
  final first = nonEmptyLines.first;
  return RegExp(
    r'^(?:#{1,6}\s+|[-*+•]\s+|\d+[.)、]\s+|>\s+)',
  ).hasMatch(first);
}

/// 递归统计草稿树中的总节点数。
int countDraftNodes(List<AiDraftNode> drafts) {
  var total = 0;
  for (final d in drafts) {
    total += 1 + countDraftNodes(d.children);
  }
  return total;
}

/// 面向用户粘贴场景的 Markdown / 多行大纲解析器：
/// 完整保留标题层级（# ~ ######）、列表缩进层级、任务勾选与代码块，不截断长度也不限行数。
List<AiDraftNode> parseMarkdownOutlineForPaste(String markdown) {
  final lines = markdown.replaceAll('\r\n', '\n').split('\n');
  final headingPattern = RegExp(r'^(#{1,6})\s+(.+)$');
  final bulletPattern = RegExp(
    r'^(\s*)(?:[-*+•]|\d+[.)、])\s+(?:\[([ xX])\]\s+)?(.+)$',
  );

  final entries = <({int level, String title, bool isTask})>[];
  var lastHeadingLevel = -1;
  var inCodeBlock = false;
  final codeBuffer = <String>[];

  void flushCodeBlock() {
    if (codeBuffer.isEmpty) return;
    final codeText = codeBuffer.join('\n').trim();
    codeBuffer.clear();
    if (codeText.isEmpty) return;
    entries.add((
      level: lastHeadingLevel >= 0 ? lastHeadingLevel + 1 : 0,
      title: codeText,
      isTask: false,
    ));
  }

  for (final rawLine in lines) {
    final trimmed = rawLine.trim();
    if (trimmed.startsWith('```')) {
      if (inCodeBlock) {
        codeBuffer.add(rawLine);
        inCodeBlock = false;
        flushCodeBlock();
      } else {
        inCodeBlock = true;
        codeBuffer.add(rawLine);
      }
      continue;
    }
    if (inCodeBlock) {
      codeBuffer.add(rawLine);
      continue;
    }
    if (trimmed.isEmpty) continue;

    final heading = headingPattern.firstMatch(trimmed);
    if (heading != null) {
      final hLevel = heading.group(1)!.length - 1;
      final title = heading.group(2)!.trim();
      if (title.isNotEmpty) {
        lastHeadingLevel = hLevel;
        entries.add((level: hLevel, title: title, isTask: false));
      }
      continue;
    }

    final bullet = bulletPattern.firstMatch(rawLine);
    if (bullet != null) {
      final indent = bullet.group(1)!.replaceAll('\t', '  ').length;
      final hasCheckbox = bullet.group(2) != null;
      final title = bullet.group(3)!.trim();
      if (title.isNotEmpty) {
        final base = lastHeadingLevel >= 0 ? lastHeadingLevel + 1 : 0;
        entries.add((
          level: base + (indent ~/ 2),
          title: title,
          isTask: hasCheckbox,
        ));
      }
      continue;
    }

    entries.add((
      level: lastHeadingLevel >= 0 ? lastHeadingLevel + 1 : 0,
      title: trimmed,
      isTask: false,
    ));
  }
  flushCodeBlock();

  if (entries.isEmpty) return const <AiDraftNode>[];
  return _buildHierarchyFromLevels(entries);
}

String _cleanExtractedTitle(String raw) {
  var text = raw.trim();
  // 去掉首尾包裹的 Markdown 加粗星号，保留内容可读性
  if (text.startsWith('**') && text.endsWith('**') && text.length > 4) {
    final inner = text.substring(2, text.length - 2);
    if (!inner.contains('**')) {
      text = inner.trim();
    }
  }
  if (text.length > 80) {
    text = '${text.substring(0, 77)}...';
  }
  return text;
}

List<AiDraftNode> _buildHierarchyFromLevels(
  List<({int level, String title, bool isTask})> entries,
) {
  final roots = <_MutableDraft>[];
  final stack = <({int level, _MutableDraft node})>[];

  for (final entry in entries) {
    final node = _MutableDraft(title: entry.title, isTask: entry.isTask);
    while (stack.isNotEmpty && stack.last.level >= entry.level) {
      stack.removeLast();
    }
    if (stack.isEmpty) {
      roots.add(node);
    } else {
      stack.last.node.children.add(node);
    }
    stack.add((level: entry.level, node: node));
  }
  return roots.map((e) => e.toImmutable()).toList();
}

class _MutableDraft {
  _MutableDraft({required this.title, required this.isTask});

  final String title;
  final bool isTask;
  final List<_MutableDraft> children = <_MutableDraft>[];

  AiDraftNode toImmutable() {
    return AiDraftNode(
      title: title,
      isTask: isTask,
      children: children.map((c) => c.toImmutable()).toList(),
    );
  }
}
