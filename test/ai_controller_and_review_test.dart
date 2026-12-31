import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_document_reader_service.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> chats = <String, NodeChatHistory>{};
  int saveProjectCalls = 0;

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => chats[nodeId];

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async =>
      chats[history.nodeId] = history;

  @override
  Future<void> deleteNodeChat(String chatKey) async => chats.remove(chatKey);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    final prefix = '${projectId}__';
    chats.removeWhere(
      (key, _) =>
          key.startsWith(prefix) || (key != 'root' && nodeIds.contains(key)),
    );
  }

  @override
  Future<void> saveProject(MindMapProject project) async {
    saveProjectCalls++;
    projects[project.id] = project;
  }
}

class _FakeEnhancedAiService implements EnhancedAiService {
  List<AiStreamChunk> streamChunks = const <AiStreamChunk>[];
  Completer<void>? streamHoldCompleter;
  String? lastContextSummary;
  List<AiImageAttachment> lastImages = const <AiImageAttachment>[];
  String? lastUserMessage;
  List<ChatMessage> lastHistory = const <ChatMessage>[];
  AiConfig? lastConfig;
  List<String> availableModels = <String>['model-a', 'model-b'];
  List<AiDraftNode> extractDrafts = const <AiDraftNode>[];
  List<AiDraftNode> decomposeDrafts = const <AiDraftNode>[];
  bool shouldFailNextStream = false;

  @override
  void close() {}

  @override
  Future<String> testConnection(AiConfig config) async {
    lastConfig = config;
    return '连接成功（${config.effectiveModelId}）';
  }

  @override
  Future<List<String>> fetchAvailableModels(AiConfig config) async {
    lastConfig = config;
    return availableModels;
  }

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async {
    return AiDraftNode(title: prompt);
  }

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async {
    lastContextSummary = contextSummary;
    return decomposeDrafts;
  }

  @override
  Future<List<AiDraftNode>> extractBranchFromDocument(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    String? instruction,
  }) async {
    lastContextSummary = contextSummary;
    lastImages = images;
    return extractDrafts;
  }

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) {
    return chatWithNodeMultimodal(
      config,
      contextSummary: contextSummary,
      history: history,
      userMessage: userMessage,
    );
  }

  @override
  Future<String> chatWithNodeMultimodal(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    bool requestStructuredProposal = false,
  }) async {
    lastConfig = config;
    lastContextSummary = contextSummary;
    lastHistory = List<ChatMessage>.from(history);
    lastUserMessage = userMessage;
    lastImages = images;
    return '非流式回复：$userMessage';
  }

  @override
  Stream<AiStreamChunk> streamChatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    bool requestStructuredProposal = false,
    AiCancellationToken? cancelToken,
  }) async* {
    lastConfig = config;
    lastContextSummary = contextSummary;
    lastHistory = List<ChatMessage>.from(history);
    lastUserMessage = userMessage;
    lastImages = images;

    if (shouldFailNextStream) {
      throw const AiServiceException('模拟流式网络异常');
    }

    for (var i = 0; i < streamChunks.length; i++) {
      if (cancelToken?.isCancelled == true) return;
      yield streamChunks[i];
      if (i == 1 && streamHoldCompleter != null) {
        final done = Completer<void>();
        cancelToken?.addListener(() {
          if (!done.isCompleted) done.complete();
        });
        unawaited(
          streamHoldCompleter!.future.then((_) {
            if (!done.isCompleted) done.complete();
          }),
        );
        await done.future;
        if (cancelToken?.isCancelled == true) return;
      }
    }
  }

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async {
    return '# $styleLabel';
  }
}

class _SpyWebReader extends AiDocumentReaderService {
  _SpyWebReader(this._delegate);

  final AiDocumentReaderService _delegate;
  final List<String> fetchedUrls = <String>[];
  final List<String?> passedFileWebUrls = <String?>[];
  final List<String?> passedImageWebUrls = <String?>[];

  @override
  bool get supportsLocalDiskFiles => _delegate.supportsLocalDiskFiles;

  @override
  Future<AiExtractedSource> readFileNodeSource({
    required String sourceId,
    required String nodeId,
    required String displayName,
    String? localPath,
    String? managedPath,
    String? webUrl,
    int maxChars = 10000,
  }) {
    passedFileWebUrls.add(webUrl);
    return _delegate.readFileNodeSource(
      sourceId: sourceId,
      nodeId: nodeId,
      displayName: displayName,
      localPath: localPath,
      managedPath: managedPath,
      webUrl: webUrl,
      maxChars: maxChars,
    );
  }

  @override
  Future<AiExtractedSource> readImageNodeSource({
    required String sourceId,
    required String nodeId,
    required String displayName,
    String? localPath,
    String? managedPath,
    String? thumbnailBase64,
    String? thumbnailMime,
    String? webUrl,
  }) {
    passedImageWebUrls.add(webUrl);
    return _delegate.readImageNodeSource(
      sourceId: sourceId,
      nodeId: nodeId,
      displayName: displayName,
      localPath: localPath,
      managedPath: managedPath,
      thumbnailBase64: thumbnailBase64,
      thumbnailMime: thumbnailMime,
      webUrl: webUrl,
    );
  }

  @override
  Future<AiExtractedSource?> readUploadedBytes({
    required String sourceId,
    required String nodeId,
    required String fileName,
    required Uint8List bytes,
    int maxChars = 10000,
  }) {
    return _delegate.readUploadedBytes(
      sourceId: sourceId,
      nodeId: nodeId,
      fileName: fileName,
      bytes: bytes,
      maxChars: maxChars,
    );
  }

  @override
  Future<AiExtractedSource> readWebLinkText({
    required String sourceId,
    required String nodeId,
    required String url,
    int maxChars = 6000,
  }) async {
    fetchedUrls.add(url);
    return AiExtractedSource(
      id: sourceId,
      nodeId: nodeId,
      label: url,
      kind: 'link',
      status: AiReadSourceStatus.ready,
      textContent: '网页抓取正文：$url',
      charCount: 16,
    );
  }
}

Uint8List _buildDocxBytes(List<String> paragraphs) {
  final archive = Archive();
  final body = paragraphs
      .map((p) => '<w:p><w:r><w:t>$p</w:t></w:r></w:p>')
      .join();
  final xml =
      '<?xml version="1.0" encoding="UTF-8"?><w:document><w:body>$body</w:body></w:document>';
  final bytes = utf8.encode(xml);
  archive.addFile(ArchiveFile('word/document.xml', bytes.length, bytes));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _buildPptxBytes(List<String> slides) {
  final archive = Archive();
  for (var i = 0; i < slides.length; i++) {
    final xml =
        '<?xml version="1.0" encoding="UTF-8"?><p:sld><a:p><a:r><a:t>${slides[i]}</a:t></a:r></a:p></p:sld>';
    final bytes = utf8.encode(xml);
    archive.addFile(
      ArchiveFile('ppt/slides/slide${i + 1}.xml', bytes.length, bytes),
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Future<MindMapController> _createController({
  required _MemoryStorage storage,
  required _FakeEnhancedAiService ai,
  AiConfig? initialAiConfig,
  bool persistAppearance = false,
}) async {
  final controller = MindMapController(
    storage: storage,
    aiService: ai,
    initialAiConfig: initialAiConfig ??
        const AiConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test-key',
          model: 'deepseek-chat',
          enableStreaming: true,
        ),
    persistAppearance: persistAppearance,
  );
  await controller.initialize();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('富多模态上下文构建与过滤测试', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('exmind_ai_ctx_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('支持真实 .md/.docx/.pptx 文件、富节点载荷、范围切换、链接抓取与排除过滤', () async {
      final mdFile = File('${tempDir.path}/notes.md')
        ..writeAsStringSync('# 需求文档\nMD_SECRET_ALPHA');
      final docxFile = File('${tempDir.path}/spec.docx')
        ..writeAsBytesSync(_buildDocxBytes(<String>['DOCX核心条款BETA']));
      final pptxFile = File('${tempDir.path}/deck.pptx')
        ..writeAsBytesSync(_buildPptxBytes(<String>['PPT第一页GAMMA', 'PPT第二页DELTA']));

      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      // 在根节点下构建多种富内容子节点
      final parentId = controller.addChildNode('root', startEdit: false)!;
      controller.renameNode(parentId, '核心模块规划');

      final mdId = controller.addChildNode(parentId, startEdit: false)!;
      final docxId = controller.addChildNode(parentId, startEdit: false)!;
      final pptxId = controller.addChildNode(parentId, startEdit: false)!;
      final codeId = controller.addChildNode(parentId, startEdit: false)!;
      final checkId = controller.addChildNode(parentId, startEdit: false)!;
      final metricId = controller.addChildNode(parentId, startEdit: false)!;
      final calloutId = controller.addChildNode(parentId, startEdit: false)!;
      final linkId = controller.addChildNode(parentId, startEdit: false)!;
      final imgId = controller.addChildNode(parentId, startEdit: false)!;
      final otherBranchId = controller.addChildNode('root', startEdit: false)!;
      controller.renameNode(otherBranchId, '无关的远端市场分支');

      final project = controller.activeProject!;
      final nodes = Map<String, MindNode>.from(project.nodes);
      nodes[mdId] = nodes[mdId]!.copyWith(
        title: '需求笔记',
        kind: NodeKind.file,
        payload: NodePayload(
          fileRef: AttachmentRef(
            id: 'f_md',
            name: 'notes.md',
            localPath: mdFile.path,
          ),
        ),
      );
      nodes[docxId] = nodes[docxId]!.copyWith(
        title: '规范文档',
        kind: NodeKind.file,
        payload: NodePayload(
          fileRef: AttachmentRef(
            id: 'f_docx',
            name: 'spec.docx',
            localPath: docxFile.path,
          ),
        ),
      );
      nodes[pptxId] = nodes[pptxId]!.copyWith(
        title: '汇报胶片',
        kind: NodeKind.file,
        payload: NodePayload(
          fileRef: AttachmentRef(
            id: 'f_pptx',
            name: 'deck.pptx',
            localPath: pptxFile.path,
          ),
        ),
      );
      nodes[codeId] = nodes[codeId]!.copyWith(
        title: '接口实现',
        kind: NodeKind.code,
        payload: NodePayload(
          codeLanguage: 'dart',
          codeContent: 'int answer() => 42;',
        ),
      );
      nodes[checkId] = nodes[checkId]!.copyWith(
        title: '上线检查项',
        kind: NodeKind.checklist,
        payload: NodePayload(
          checklistItems: const <NodeChecklistItem>[
            NodeChecklistItem(id: 'c1', text: '压测通过', isDone: true),
            NodeChecklistItem(id: 'c2', text: '灰度放量', isDone: false),
          ],
        ),
      );
      nodes[metricId] = nodes[metricId]!.copyWith(
        title: '留存指标',
        kind: NodeKind.metric,
        payload: NodePayload(
          metricValue: '68',
          metricTarget: '80',
          metricUnit: '%',
          metricProgress: 0.85,
        ),
      );
      nodes[calloutId] = nodes[calloutId]!.copyWith(
        title: '关键风险',
        kind: NodeKind.callout,
        payload: NodePayload(calloutTone: 'risk'),
      );
      nodes[linkId] = nodes[linkId]!.copyWith(
        title: '参考文档链接',
        kind: NodeKind.link,
        payload: NodePayload(
          linkUrl: 'https://example.com/spec',
          linkDomain: 'example.com',
          linkDescription: 'API 设计规范',
        ),
      );
      nodes[imgId] = nodes[imgId]!.copyWith(
        title: '架构草图.png',
        kind: NodeKind.image,
        payload: NodePayload(
          thumbnailBase64: base64Encode(<int>[1, 2, 3, 4]),
          thumbnailMime: 'image/png',
        ),
      );
      await controller.importProject(project.copyWith(nodes: nodes));
      await controller.flushSave();

      final spyReader = _SpyWebReader(AiDocumentReaderService.instance);

      // 1. 同步摘要包含富节点字段
      expect(controller.buildNodeContextSummary(codeId), contains('answer() => 42'));
      expect(controller.buildNodeContextSummary(checkId), contains('[x] 压测通过'));
      expect(controller.buildNodeContextSummary(metricId), contains('68%'));
      expect(controller.buildNodeContextSummary(calloutId), contains('risk'));
      expect(
        controller.buildNodeContextSummary(linkId),
        contains('https://example.com/spec'),
      );

      // 2. branchSubtree 自动读取全部子孙文件/图片/富载荷，默认不联网抓取 link
      final branchBundle = await controller.buildAiContextBundle(
        parentId,
        scope: AiContextScope.branchSubtree,
        fetchWebLinks: false,
        documentReader: spyReader,
      );
      expect(branchBundle.textContext, contains('MD_SECRET_ALPHA'));
      expect(branchBundle.textContext, contains('DOCX核心条款BETA'));
      expect(branchBundle.textContext, contains('PPT第一页GAMMA'));
      expect(branchBundle.textContext, contains('PPT第二页DELTA'));
      expect(branchBundle.textContext, contains('answer() => 42'));
      expect(branchBundle.textContext, contains('压测通过'));
      expect(branchBundle.textContext, contains('85%'));
      expect(branchBundle.images.length, 1);
      expect(spyReader.fetchedUrls, isEmpty);

      // 3. 开启 fetchWebLinks 时抓取网页链接
      final webBundle = await controller.buildAiContextBundle(
        parentId,
        scope: AiContextScope.branchSubtree,
        fetchWebLinks: true,
        documentReader: spyReader,
      );
      expect(spyReader.fetchedUrls, <String>['https://example.com/spec']);
      expect(webBundle.textContext, contains('网页抓取正文：https://example.com/spec'));

      // 4. excludedSourceIds 保留芯片可见，但跳过注入正文/图片且不触发网络抓取
      final mdSourceId = 'file:$mdId:f_md';
      final imgSourceId = 'image:$imgId';
      final linkSourceId = 'link:$linkId';
      spyReader.fetchedUrls.clear();
      controller.toggleAiSourceExcluded(mdSourceId);
      controller.toggleAiSourceExcluded(imgSourceId);
      controller.toggleAiSourceExcluded(linkSourceId);
      final filtered = await controller.buildAiContextBundle(
        parentId,
        scope: AiContextScope.branchSubtree,
        fetchWebLinks: true,
        documentReader: spyReader,
      );
      expect(filtered.sources.any((s) => s.id == mdSourceId), true);
      expect(filtered.sources.any((s) => s.id == imgSourceId), true);
      expect(filtered.textContext, isNot(contains('MD_SECRET_ALPHA')));
      expect(filtered.images, isEmpty);
      expect(spyReader.fetchedUrls, isEmpty);

      controller.clearAiExcludedSources();
      expect(controller.aiExcludedSourceIds, isEmpty);

      // 5. wholeMap 范围附带整张导图紧凑大纲
      final wholeBundle = await controller.buildAiContextBundle(
        parentId,
        scope: AiContextScope.wholeMap,
        documentReader: spyReader,
      );
      expect(wholeBundle.textContext, contains('【整张导图大纲】'));
      expect(wholeBundle.textContext, contains('无关的远端市场分支'));
    });
  });

  group('流式对话、取消保留、编辑重发与文档提炼测试', () {
    test('支持流式推理增量、停止生成保留半截回复、重新生成、编辑重发与删除', () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      // 1. 完整流式回复（含推理内容 + modelName）
      ai.streamChunks = const <AiStreamChunk>[
        AiStreamChunk(reasoningDelta: '先分析目标'),
        AiStreamChunk(reasoningDelta: '，再拆解步骤。'),
        AiStreamChunk(contentDelta: '第一步：'),
        AiStreamChunk(contentDelta: '完成原型设计。'),
        AiStreamChunk(done: true),
      ];
      final msg1 = await controller.sendNodeChatMessage('root', '怎么规划原型？');
      expect(msg1.content, '第一步：完成原型设计。');
      expect(msg1.reasoning, '先分析目标，再拆解步骤。');
      expect(msg1.modelName, 'deepseek-chat');
      expect(controller.nodeChatStreamingDraft('root'), isNull);
      expect(controller.nodeChatMessages('root').length, 2);

      // 2. 中途停止生成：保留已接收的部分回复且不抛错
      ai.streamHoldCompleter = Completer<void>();
      ai.streamChunks = const <AiStreamChunk>[
        AiStreamChunk(reasoningDelta: '思考中'),
        AiStreamChunk(contentDelta: '已完成一半的内容'),
        AiStreamChunk(contentDelta: '不应出现的后半段'),
        AiStreamChunk(done: true),
      ];
      final future = controller.sendNodeChatMessage('root', '生成长方案');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        controller.nodeChatStreamingDraft('root')?.content,
        '已完成一半的内容',
      );
      controller.stopNodeChatGeneration('root');
      final partialMsg = await future;
      expect(partialMsg.content, '已完成一半的内容');
      expect(partialMsg.reasoning, '思考中');
      expect(controller.nodeChatMessages('root').length, 4);

      // 3. 重新生成最后一条回复
      ai.streamHoldCompleter = null;
      ai.streamChunks = const <AiStreamChunk>[
        AiStreamChunk(contentDelta: '重新生成的完整回答'),
        AiStreamChunk(done: true),
      ];
      final regenerated = await controller.regenerateLastNodeChatReply('root');
      expect(regenerated?.content, '重新生成的完整回答');
      expect(controller.nodeChatMessages('root').length, 4);

      // 4. 编辑第一条用户消息并截断后续重发
      final firstUserId = controller.nodeChatMessages('root').first.id;
      ai.streamChunks = const <AiStreamChunk>[
        AiStreamChunk(contentDelta: '新问题的答案'),
        AiStreamChunk(done: true),
      ];
      final edited = await controller.editAndResendNodeChatMessage(
        'root',
        firstUserId,
        '改写后的问题',
      );
      expect(edited?.content, '新问题的答案');
      expect(controller.nodeChatMessages('root').length, 2);
      expect(controller.nodeChatMessages('root').first.content, '改写后的问题');

      // 5. 删除单条消息
      await controller.deleteNodeChatMessage('root', edited!.id);
      expect(controller.nodeChatMessages('root').length, 1);
      final chatKey = MindMapController.chatStorageKey(
        controller.activeProject!.id,
        'root',
      );
      expect(storage.chats[chatKey]?.messages.length, 1);
    });

    test('extractBranchFromNodeDocument 支持富节点类型并进入待审阅状态', () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      ai.extractDrafts = const <AiDraftNode>[
        AiDraftNode(
          title: '核心验收清单',
          kind: 'checklist',
          checklistItems: <String>['项 A', '项 B'],
        ),
        AiDraftNode(
          title: '示例脚本',
          kind: 'code',
          codeLanguage: 'python',
          codeContent: 'print("ok")',
        ),
        AiDraftNode(
          title: '延迟指标',
          kind: 'metric',
          metricValue: '120',
          metricTarget: '100',
          metricUnit: 'ms',
        ),
        AiDraftNode(
          title: '兼容风险',
          kind: 'callout',
          calloutTone: 'risk',
        ),
      ];
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      final added = await controller.extractBranchFromNodeDocument('root');
      expect(added, 4);
      expect(controller.hasPendingAiReview, true);
      expect(controller.pendingAiReview?.totalCount, 4);
      expect(controller.pendingAiReview?.summary, contains('AI 文档/图片提炼'));

      final kinds = controller.activeProject!.nodes['root']!.childrenIds
          .map((id) => controller.activeProject!.nodes[id]!.kind)
          .toSet();
      expect(
        kinds,
        containsAll(<NodeKind>{
          NodeKind.checklist,
          NodeKind.code,
          NodeKind.metric,
          NodeKind.callout,
        }),
      );
    });
  });

  group('Pending AI Nodes 审阅流与 Action Proposal 测试', () {
    test('全部接受保留撤销记录、筛选保留联动父子勾选、全部拒绝不留幽灵撤销', () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      ai.decomposeDrafts = const <AiDraftNode>[
        AiDraftNode(
          title: '分支 A',
          children: <AiDraftNode>[
            AiDraftNode(title: '子项 A1', isTask: true),
            AiDraftNode(title: '子项 A2', isTask: true),
          ],
        ),
        AiDraftNode(title: '分支 B', isTask: true),
      ];
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      final initialCount = controller.activeProject!.nodes.length;

      // 1. 拆解进入待审阅，然后全部拒绝 -> 精确恢复且无幽灵撤销
      await controller.decomposeNodeWithAi('root');
      expect(controller.hasPendingAiReview, true);
      expect(controller.pendingAiReview!.totalCount, 4);
      expect(controller.canUndo, true);
      controller.rejectAllPendingAiNodes();
      expect(controller.hasPendingAiReview, false);
      expect(controller.activeProject!.nodes.length, initialCount);
      expect(controller.canUndo, false);

      // 2. 再次拆解并测试父子联动勾选 + 仅保留选中
      await controller.decomposeNodeWithAi('root');
      final review = controller.pendingAiReview!;
      final branchAId = controller.activeProject!.nodes.values
          .firstWhere((n) => n.title == '分支 A')
          .id;
      final childA1Id = controller.activeProject!.nodes.values
          .firstWhere((n) => n.title == '子项 A1')
          .id;
      final childA2Id = controller.activeProject!.nodes.values
          .firstWhere((n) => n.title == '子项 A2')
          .id;
      final branchBId = controller.activeProject!.nodes.values
          .firstWhere((n) => n.title == '分支 B')
          .id;

      expect(review.keptCount, 4);
      // 取消父节点分支 A，连带取消 A1 和 A2
      controller.togglePendingAiNodeKept(branchAId);
      expect(controller.isPendingAiNodeKept(branchAId), false);
      expect(controller.isPendingAiNodeKept(childA1Id), false);
      expect(controller.isPendingAiNodeKept(childA2Id), false);
      expect(controller.isPendingAiNodeKept(branchBId), true);

      // 重新勾选 A1，连带自动勾选祖先分支 A，但 A2 保持未勾选
      controller.togglePendingAiNodeKept(childA1Id);
      expect(controller.isPendingAiNodeKept(branchAId), true);
      expect(controller.isPendingAiNodeKept(childA1Id), true);
      expect(controller.isPendingAiNodeKept(childA2Id), false);

      controller.keepSelectedPendingAiNodes();
      expect(controller.hasPendingAiReview, false);
      expect(controller.activeProject!.nodes.containsKey(branchAId), true);
      expect(controller.activeProject!.nodes.containsKey(childA1Id), true);
      expect(controller.activeProject!.nodes.containsKey(childA2Id), false);
      expect(controller.activeProject!.nodes.containsKey(branchBId), true);

      // 3. 再次拆解并测试全部接受（Ctrl+Z 仍可撤销）
      final beforeAccept = controller.activeProject!.nodes.length;
      await controller.decomposeNodeWithAi('root');
      controller.acceptAllPendingAiNodes();
      expect(controller.hasPendingAiReview, false);
      expect(controller.activeProject!.nodes.length, beforeAccept + 4);
      controller.undo();
      expect(controller.activeProject!.nodes.length, beforeAccept);
    });

    test('applyAiActionProposal 合并更新标题/备注/属性并添加富节点进入审阅', () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      final targetId = controller.addChildNode('root', startEdit: false)!;
      controller.renameNode(targetId, '旧标题');
      controller.updateNodeDetails(
        nodeId: targetId,
        note: '原有备注',
        dueDate: null,
      );

      ai.streamChunks = const <AiStreamChunk>[
        AiStreamChunk(
          contentDelta: '''好的，建议这样调整：
```exmind-action
{"summary":"更新目标节点并补齐执行清单","updateTitle":"新标题","appendNote":"补充说明","upsertProps":{"优先级":"P0"},"addChildren":[{"title":"执行清单","kind":"checklist","checklistItems":["准备数据","完成回归"]}]}
```''',
        ),
        AiStreamChunk(done: true),
      ];

      final reply = await controller.sendNodeChatMessage(
        targetId,
        '帮我完善该节点',
        requestStructuredProposal: true,
      );
      expect(reply.actionProposal, isNotNull);
      expect(reply.content, isNot(contains('exmind-action')));

      final applied = controller.applyAiActionProposal(targetId, reply.id);
      expect(applied, 1);
      final updated = controller.activeProject!.nodes[targetId]!;
      expect(updated.title, '新标题');
      expect(updated.note, contains('原有备注'));
      expect(updated.note, contains('补充说明'));
      expect(updated.customProps['优先级'], 'P0');
      expect(controller.hasPendingAiReview, true);

      final chatKey = MindMapController.chatStorageKey(
        controller.activeProject!.id,
        targetId,
      );
      expect(
        storage.chats[chatKey]!.messages.last.actionProposal!.applied,
        true,
      );
      // 重复应用应为空操作
      expect(controller.applyAiActionProposal(targetId, reply.id), 0);
    });
  });

  group('多服务商 AiConfig 持久化与旧版迁移测试', () {
    test('兼容旧版偏好迁移，并支持 _prefAiConfigV2 全量回环保存与模型管理', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.ai.baseUrl': 'https://api.openai.com/v1',
        'exmind.ai.apiKey': 'sk-legacy-123',
        'exmind.ai.model': 'gpt-4o-mini',
        'exmind.ai.temperature': 0.7,
      });

      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      final controller = await _createController(
        storage: storage,
        ai: ai,
        persistAppearance: true,
      );

      expect(controller.aiConfig.baseUrl, 'https://api.openai.com/v1');
      expect(controller.aiConfig.apiKey, 'sk-legacy-123');
      expect(controller.aiConfig.model, 'gpt-4o-mini');
      expect(controller.aiConfig.temperature, closeTo(0.7, 0.001));

      const providerB = AiProviderProfile(
        id: 'custom_b',
        name: '自定义服务商',
        baseUrl: 'http://127.0.0.1:11434/v1',
        models: <AiModelEntry>[
          AiModelEntry(id: 'qwen2.5:14b', supportsReasoning: true),
          AiModelEntry(id: 'llava:latest', supportsVision: true),
        ],
      );
      controller.upsertAiProvider(providerB, activate: true);
      controller.selectAiModel('custom_b', 'llava:latest');
      controller.setAiReasoningEffort(AiReasoningEffort.high);

      final fetched = await controller.fetchAvailableModelsForProvider(providerB);
      expect(fetched, <String>['model-a', 'model-b']);
      final ping = await controller.testProviderConnection(
        providerB,
        modelId: 'llava:latest',
      );
      expect(ping, contains('llava:latest'));

      // 等待防抖写入 SharedPreferences
      await Future<void>.delayed(const Duration(milliseconds: 380));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('exmind.ai.config_v2'), isNotNull);
      expect(prefs.getString('exmind.ai.model'), 'llava:latest');
      controller.dispose();

      // 重新构造控制器验证 V2 偏好回环加载
      final reloaded = await _createController(
        storage: storage,
        ai: ai,
        persistAppearance: true,
      );
      addTearDown(reloaded.dispose);
      expect(reloaded.aiConfig.activeProvider.id, 'custom_b');
      expect(reloaded.aiConfig.activeModel.id, 'llava:latest');
      expect(reloaded.aiConfig.reasoningEffort, AiReasoningEffort.high);
      expect(reloaded.aiConfig.resolvedProviders.length, 2);

      reloaded.removeAiProvider('custom_b');
      expect(reloaded.aiConfig.resolvedProviders.length, 1);
      expect(reloaded.aiConfig.activeProvider.id, isNot('custom_b'));
    });
  });

  group('分享预览模式（Shared Preview Mode）隔离测试', () {
    test('预览不写入本地存储，退出无损恢复，保存副本生成独立新项目', () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      final userProjId = controller.activeProject!.id;
      final userAdded = controller.addChildNode('root', startEdit: false)!;
      controller.renameNode(userAdded, '用户自己的节点');
      await controller.flushSave();
      final savesBeforePreview = storage.saveProjectCalls;
      final undoBeforePreview = controller.canUndo;
      final userProjNodeCount = controller.activeProject!.nodes.length;

      final sharedProj = MindMapProject.createEmpty(
        id: 'shared_orig_id',
        name: '朋友分享的架构图',
      );
      final expiresAt = DateTime.utc(2027, 1, 1);
      controller.enterSharedPreviewMode(
        sharedProject: sharedProj,
        shareId: 'share_abc',
        expiresAt: expiresAt,
      );
      expect(controller.isViewingSharedProject, true);
      expect(controller.sharedPreviewShareId, 'share_abc');
      expect(controller.sharedPreviewExpiresAt, expiresAt);
      expect(controller.activeProject!.id, 'shared_orig_id');

      // 预览期间编辑并调用 flushSave 不得写入本地存储或篡改索引
      final tempChild = controller.addChildNode('root', startEdit: false)!;
      controller.renameNode(tempChild, '临时批注');
      await controller.flushSave();
      expect(storage.saveProjectCalls, savesBeforePreview);
      expect(storage.projects.containsKey('shared_orig_id'), false);
      expect(
        controller.index.projects.any((p) => p.id == 'shared_orig_id'),
        false,
      );

      // 退出无损恢复原项目与撤销栈
      controller.exitSharedPreviewMode();
      expect(controller.isViewingSharedProject, false);
      expect(controller.activeProject!.id, userProjId);
      expect(controller.activeProject!.nodes.length, userProjNodeCount);
      expect(controller.canUndo, undoBeforePreview);
      expect(controller.selectedNodeId, userAdded);

      // 再次进入并保存到「我的 ExMind」 -> 生成新 ID 并持久化
      controller.enterSharedPreviewMode(
        sharedProject: sharedProj,
        shareId: 'share_xyz',
      );
      final cloned = await controller.saveSharedPreviewToMyExMind();
      expect(cloned, isNotNull);
      expect(cloned!.id, isNot('shared_orig_id'));
      expect(cloned.id, isNot(userProjId));
      expect(controller.isViewingSharedProject, false);
      expect(controller.activeProject!.id, cloned.id);
      expect(storage.projects.containsKey(cloned.id), true);
      expect(controller.index.projects.any((p) => p.id == cloned.id), true);
    });
  });

  group('安全外链门控与多画布审阅隔离回归测试 (#2B & #8)', () {
    test('fetchWebLinks: false 时文件/附件/图片节点不传入 webFallbackUrl', () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      final rootId = controller.activeProject!.rootNodeId;
      final fileNodeId = controller.addChildNode(rootId, startEdit: false)!;
      final imgNodeId = controller.addChildNode(rootId, startEdit: false)!;
      final project = controller.activeProject!;
      final nodes = Map<String, MindNode>.from(project.nodes);
      nodes[fileNodeId] = nodes[fileNodeId]!.copyWith(
        title: '远程文件',
        kind: NodeKind.file,
        payload: NodePayload(
          fileRef: const AttachmentRef(
            id: 'rf1',
            name: 'remote.txt',
            webFallbackUrl: 'https://example.com/remote.txt',
          ),
        ),
        attachments: const <AttachmentRef>[
          AttachmentRef(
            id: 'ra1',
            name: 'extra.md',
            webFallbackUrl: 'https://example.com/extra.md',
          ),
        ],
      );
      nodes[imgNodeId] = nodes[imgNodeId]!.copyWith(
        title: '远程图片.png',
        kind: NodeKind.image,
        payload: NodePayload(
          imageWebUrl: 'https://example.com/pic.png',
        ),
      );
      await controller.importProject(project.copyWith(nodes: nodes));

      final spy = _SpyWebReader(AiDocumentReaderService.instance);
      await controller.buildAiContextBundle(
        rootId,
        scope: AiContextScope.branchSubtree,
        fetchWebLinks: false,
        documentReader: spy,
      );
      expect(spy.passedFileWebUrls.every((u) => u == null), isTrue);
      expect(spy.passedImageWebUrls.every((u) => u == null), isTrue);

      // 开启 fetchWebLinks 且未排除时允许透传
      spy.passedFileWebUrls.clear();
      spy.passedImageWebUrls.clear();
      await controller.buildAiContextBundle(
        rootId,
        scope: AiContextScope.branchSubtree,
        fetchWebLinks: true,
        documentReader: spy,
      );
      expect(spy.passedFileWebUrls, contains('https://example.com/remote.txt'));
      expect(spy.passedFileWebUrls, contains('https://example.com/extra.md'));
      expect(spy.passedImageWebUrls, contains('https://example.com/pic.png'));
    });

    test('rejectAllPendingAiNodes 保留中间手动编辑且不影响第二张画布', () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService();
      ai.decomposeDrafts = const <AiDraftNode>[
        AiDraftNode(title: 'AI建议1'),
        AiDraftNode(title: 'AI建议2'),
      ];
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      final sheet1Id = controller.activeSheetId!;
      final sheet1Root = controller.activeProject!.rootNodeId;

      await controller.decomposeNodeWithAi(sheet1Root);
      expect(controller.hasPendingAiReview, isTrue);
      expect(controller.pendingAiReview!.sheetId, sheet1Id);

      // AI 拆解后用户手动添加一个节点
      final manualId = controller.addChildNode(sheet1Root, startEdit: false)!;
      controller.renameNode(manualId, '用户手动新增');

      // 拒绝 AI 建议：仅移除 AI 新增节点，保留手动新增节点
      controller.rejectAllPendingAiNodes();
      expect(controller.hasPendingAiReview, isFalse);
      expect(
        controller.activeProject!.nodes.values
            .any((n) => n.title == 'AI建议1' || n.title == 'AI建议2'),
        isFalse,
      );
      expect(
        controller.activeProject!.nodes.values
            .any((n) => n.title == '用户手动新增'),
        isTrue,
      );

      // 在画布 1 重新触发 AI 拆解后切到画布 2，画布 2 不应暴露画布 1 的待审阅状态
      await controller.decomposeNodeWithAi(sheet1Root);
      expect(controller.hasPendingAiReview, isTrue);
      controller.addSheet(title: '画布 2');
      final sheet2Root = controller.activeProject!.rootNodeId;
      final sheet2Node = controller.addChildNode(sheet2Root, startEdit: false)!;
      controller.renameNode(sheet2Node, '画布2独立节点');
      expect(controller.hasPendingAiReview, isFalse);
      controller.rejectAllPendingAiNodes();
      expect(
        controller.activeProject!.nodes.values
            .any((n) => n.title == '画布2独立节点'),
        isTrue,
      );
    });
  });

  group('AI 上下文偏好持久化、编辑确认模式与温度范围测试', () {
    test('aiContextScope 与 aiFetchWebLinks 写入本机偏好并在重启后准确恢复，且不污染导图 JSON',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = _MemoryStorage();
      final controller = MindMapController(
        storage: storage,
        aiService: _FakeEnhancedAiService(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await controller.initialize();

      expect(controller.aiContextScope, AiContextScope.nodeOnly);
      expect(controller.aiFetchWebLinks, isFalse);

      controller.setAiContextScope(AiContextScope.wholeMap);
      controller.setAiFetchWebLinks(true);
      controller.setAiEditConfirmationMode(
        AiEditConfirmationMode.directApplyWithUndo,
      );
      controller.updateAiConfig(
        controller.aiConfig.copyWith(temperature: 1.4),
      );

      await Future<void>.delayed(const Duration(milliseconds: 380));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('exmind.ai.contextScope'), 'wholeMap');
      expect(prefs.getBool('exmind.ai.fetchWebLinks'), isTrue);

      // 确认导图项目 JSON 不包含任何 AI 本机偏好
      final projectJson = jsonEncode(controller.activeProject!.toJson());
      expect(projectJson, isNot(contains('editConfirmationMode')));
      expect(projectJson, isNot(contains('aiContextScope')));
      expect(projectJson, isNot(contains('aiFetchWebLinks')));

      controller.dispose();

      // 重新构造控制器验证完整重启恢复
      final reloaded = MindMapController(
        storage: storage,
        aiService: _FakeEnhancedAiService(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await reloaded.initialize();
      addTearDown(reloaded.dispose);

      expect(reloaded.aiContextScope, AiContextScope.wholeMap);
      expect(reloaded.aiFetchWebLinks, isTrue);
      expect(
        reloaded.aiConfig.editConfirmationMode,
        AiEditConfirmationMode.directApplyWithUndo,
      );
      expect(reloaded.aiConfig.temperature, closeTo(1.4, 1e-6));
    });

    test('缺失或无法识别的本机偏好值安全回退到默认配置，不抛异常', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.ai.contextScope': 'unknown_scope_value',
        'exmind.ai.fetchWebLinks': 'not_a_bool',
        'exmind.ai.config_v2': jsonEncode(<String, dynamic>{
          'baseUrl': 'https://api.deepseek.com/v1',
          'model': 'deepseek-chat',
          'temperature': 1.5,
          'editConfirmationMode': 'legacy_invalid_mode',
        }),
      });
      final controller = MindMapController(
        storage: _MemoryStorage(),
        aiService: _FakeEnhancedAiService(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await controller.initialize();
      addTearDown(controller.dispose);

      expect(controller.aiContextScope, AiContextScope.nodeOnly);
      expect(controller.aiFetchWebLinks, isFalse);
      expect(
        controller.aiConfig.editConfirmationMode,
        AiEditConfirmationMode.reviewBeforeApply,
      );
      expect(controller.aiConfig.temperature, closeTo(1.5, 1e-6));

      // 缺少 editConfirmationMode 字段的旧版 JSON 也默认回退到 reviewBeforeApply
      final legacyDecoded = AiConfig.fromJson(const <String, dynamic>{
        'baseUrl': 'https://api.openai.com/v1',
        'model': 'gpt-4o-mini',
      });
      expect(
        legacyDecoded.editConfirmationMode,
        AiEditConfirmationMode.reviewBeforeApply,
      );
    });

    test('reviewBeforeApply 与 directApplyWithUndo 分别控制三类 AI 写入并保留单步撤销与画布动效',
        () async {
      final storage = _MemoryStorage();
      final ai = _FakeEnhancedAiService()
        ..decomposeDrafts = const <AiDraftNode>[
          AiDraftNode(title: '拆解子任务 A', isTask: true),
          AiDraftNode(title: '拆解子任务 B', isTask: true),
        ]
        ..extractDrafts = const <AiDraftNode>[
          AiDraftNode(title: '文档提炼分支 1'),
        ];
      final controller = await _createController(storage: storage, ai: ai);
      addTearDown(controller.dispose);

      final rootId = controller.activeProject!.rootNodeId;
      final initialCount = controller.activeProject!.nodes.length;

      // 默认模式为 reviewBeforeApply
      expect(
        controller.aiConfig.editConfirmationMode,
        AiEditConfirmationMode.reviewBeforeApply,
      );

      // 1. reviewBeforeApply: 三类 AI 写入均进入待审阅
      await controller.decomposeNodeWithAi(rootId);
      expect(controller.hasPendingAiReview, isTrue);
      controller.acceptAllPendingAiNodes();

      final converted = controller.convertAiReplyToChildNodes(
        rootId,
        '- 回复建议 A\n- 回复建议 B',
      );
      expect(converted, 2);
      expect(controller.hasPendingAiReview, isTrue);
      controller.acceptAllPendingAiNodes();

      await controller.extractBranchFromNodeDocument(rootId);
      expect(controller.hasPendingAiReview, isTrue);
      controller.acceptAllPendingAiNodes();

      // 2. directApplyWithUndo: 三类 AI 写入均直接落盘、触发画布动效且支持单步撤销
      controller.setAiEditConfirmationMode(
        AiEditConfirmationMode.directApplyWithUndo,
      );

      // 2a. decomposeNodeWithAi
      final beforeDecompose = controller.activeProject!.nodes.length;
      final beforeDecomposeEffectId =
          controller.aiCanvasEffectListenable.value?.id ?? 0;
      final decomposed = await controller.decomposeNodeWithAi(rootId);
      expect(decomposed, 2);
      expect(controller.hasPendingAiReview, isFalse);
      expect(controller.activeProject!.nodes.length, beforeDecompose + 2);
      expect(
        controller.aiCanvasEffectListenable.value?.kind,
        AiCanvasEffectKind.nodesInserted,
      );
      expect(
        controller.aiCanvasEffectListenable.value!.id,
        greaterThan(beforeDecomposeEffectId),
      );
      controller.undo();
      expect(controller.activeProject!.nodes.length, beforeDecompose);

      // 2b. convertAiReplyToChildNodes
      final beforeConvert = controller.activeProject!.nodes.length;
      final beforeConvertEffectId =
          controller.aiCanvasEffectListenable.value?.id ?? 0;
      final directConverted = controller.convertAiReplyToChildNodes(
        rootId,
        '- 直接写入项 1\n- 直接写入项 2',
      );
      expect(directConverted, 2);
      expect(controller.hasPendingAiReview, isFalse);
      expect(controller.activeProject!.nodes.length, beforeConvert + 2);
      expect(
        controller.aiCanvasEffectListenable.value!.id,
        greaterThan(beforeConvertEffectId),
      );
      controller.undo();
      expect(controller.activeProject!.nodes.length, beforeConvert);

      // 2c. extractBranchFromNodeDocument
      final beforeExtract = controller.activeProject!.nodes.length;
      final beforeExtractEffectId =
          controller.aiCanvasEffectListenable.value?.id ?? 0;
      final directExtracted =
          await controller.extractBranchFromNodeDocument(rootId);
      expect(directExtracted, 1);
      expect(controller.hasPendingAiReview, isFalse);
      expect(controller.activeProject!.nodes.length, beforeExtract + 1);
      expect(
        controller.aiCanvasEffectListenable.value!.id,
        greaterThan(beforeExtractEffectId),
      );
      controller.undo();
      expect(controller.activeProject!.nodes.length, beforeExtract);

      // 3. 非 AI 的 Markdown 大纲粘贴在两种模式下均不进入待审阅
      controller.setAiEditConfirmationMode(
        AiEditConfirmationMode.reviewBeforeApply,
      );
      final beforePaste = controller.activeProject!.nodes.length;
      final pasted = controller.pasteMarkdownSplitAsNodes(
        '- 大纲项 1\n- 大纲项 2',
        targetParentId: rootId,
      );
      expect(pasted, 2);
      expect(controller.hasPendingAiReview, isFalse);
      expect(controller.activeProject!.nodes.length, beforePaste + 2);
      controller.undo();
      expect(controller.activeProject!.nodes.length, beforePaste);
      expect(initialCount, greaterThan(0));
    });
  });
}
