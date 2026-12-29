import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/services/ai_document_reader_io.dart';
import 'package:exmind/services/ai_document_reader_service.dart';
import 'package:exmind/services/ai_document_reader_web.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Uint8List _zipEntries(Map<String, String> files) {
  final archive = Archive();
  files.forEach((path, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('AiConfig 多服务商 / 多模型 / 推理强度测试', () {
    test('旧版单配置构造自动合成服务商，并保持 baseUrl/apiKey/model 兼容', () {
      const legacy = AiConfig(
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-legacy',
        model: 'deepseek-chat',
      );
      expect(legacy.resolvedProviders.length, 1);
      expect(legacy.activeProvider.id, 'deepseek');
      expect(legacy.activeModel.id, 'deepseek-chat');
      expect(legacy.activeModelDisplayName, 'deepseek-chat');
      expect(legacy.isConfigured, true);
      expect(legacy.reasoningEffort, AiReasoningEffort.off);
      expect(legacy.reasoningEffort.apiValue, isNull);
      expect(legacy.enableStreaming, true);
      expect(legacy.contextCharBudget, 16000);
    });

    test('多服务商 JSON 往返、allModels、切换、新增与删除同步更新活动字段', () {
      final base = const AiConfig().upsertProvider(
        const AiProviderProfile(
          id: 'p_openai',
          name: 'OpenAI',
          baseUrl: 'https://api.openai.com/v1',
          apiKey: 'sk-openai',
          models: <AiModelEntry>[
            AiModelEntry(
              id: 'gpt-4o-mini',
              supportsVision: true,
              supportsStreaming: true,
            ),
            AiModelEntry(
              id: 'o4-mini',
              supportsVision: true,
              supportsStreaming: true,
              supportsReasoning: true,
            ),
          ],
        ),
        activate: true,
      );

      final withBoth = base.upsertProvider(
        const AiProviderProfile(
          id: 'p_local',
          name: '本地 Ollama',
          baseUrl: 'http://127.0.0.1:11434/v1',
          models: <AiModelEntry>[
            AiModelEntry(id: 'qwen2.5:7b'),
          ],
        ),
      );

      expect(withBoth.baseUrl, 'https://api.openai.com/v1');
      expect(withBoth.apiKey, 'sk-openai');
      expect(withBoth.model, 'gpt-4o-mini');
      expect(withBoth.activeSupportsVision, true);
      expect(withBoth.allModels.length, 4); // 默认 DeepSeek(1) + OpenAI(2) + Ollama(1)

      // 切换模型并设置推理强度
      final switched = withBoth
          .selectModel('p_openai', 'o4-mini')
          .copyWith(
            reasoningEffort: AiReasoningEffort.high,
            customSystemPrompt: '输出尽量简洁',
            contextCharBudget: 24000,
            enableStreaming: false,
          );
      expect(switched.activeModel.id, 'o4-mini');
      expect(switched.activeModel.supportsReasoning, true);
      expect(switched.model, 'o4-mini');
      expect(switched.reasoningEffort, AiReasoningEffort.high);
      expect(switched.reasoningEffort.apiValue, 'high');

      // JSON 持久化与恢复：默认 toJson 剥离明文 apiKey，includeSecrets: true 保留完整字段
      final safeJson = switched.toJson();
      expect(safeJson.containsKey('apiKey'), false);
      expect(
        (safeJson['providers'] as List<dynamic>)
            .every((p) => !(p as Map<String, dynamic>).containsKey('apiKey')),
        true,
      );
      final restoredSafe = AiConfig.fromJson(safeJson);
      expect(restoredSafe.activeProviderId, 'p_openai');
      expect(restoredSafe.activeModelId, 'o4-mini');
      expect(restoredSafe.apiKey, '');
      expect(restoredSafe.reasoningEffort, AiReasoningEffort.high);
      expect(restoredSafe.customSystemPrompt, '输出尽量简洁');
      expect(restoredSafe.contextCharBudget, 24000);
      expect(restoredSafe.enableStreaming, false);

      final restored = AiConfig.fromJson(switched.toJson(includeSecrets: true));
      expect(restored.activeProviderId, 'p_openai');
      expect(restored.activeModelId, 'o4-mini');
      expect(restored.apiKey, 'sk-openai');

      // 旧式 copyWith(baseUrl/apiKey/model) 同步更新当前激活服务商条目
      final legacyUpdated = restored.copyWith(
        apiKey: 'sk-openai-new',
        model: 'gpt-4o',
      );
      expect(legacyUpdated.apiKey, 'sk-openai-new');
      expect(legacyUpdated.activeProvider.apiKey, 'sk-openai-new');
      expect(legacyUpdated.model, 'gpt-4o');
      expect(legacyUpdated.activeModel.id, 'gpt-4o');
      expect(legacyUpdated.activeSupportsVision, true);

      // 删除激活服务商后自动回退到剩余首个服务商
      final afterRemove = legacyUpdated.removeProvider('p_openai');
      expect(afterRemove.resolvedProviders.any((p) => p.id == 'p_openai'), false);
      expect(afterRemove.activeProviderId, 'deepseek');
    });

    test('从旧版不含 providers 字段的 JSON 平滑迁移', () {
      final migrated = AiConfig.fromJson(const <String, dynamic>{
        'baseUrl': 'http://127.0.0.1:11434/v1',
        'apiKey': '',
        'model': 'deepseek-r1:8b',
        'temperature': 0.7,
      });
      expect(migrated.isLocalEndpoint, true);
      expect(migrated.isConfigured, true);
      expect(migrated.activeProvider.name, '本地 Ollama');
      expect(migrated.activeModel.supportsReasoning, true);
      expect(migrated.temperature, 0.7);
    });

    test('AiDraftNode 支持可选富节点字段解析并向后兼容普通节点', () {
      final rich = AiDraftNode.fromJson(const <String, dynamic>{
        'title': '性能指标',
        'kind': 'metric',
        'metricValue': '120',
        'metricTarget': '90',
        'metricUnit': 'fps',
        'children': <Map<String, dynamic>>[
          <String, dynamic>{
            'title': '清单',
            'kind': 'checklist',
            'checklistItems': <String>['验证冷启动', '验证帧率'],
          },
          <String, dynamic>{
            'title': '示例代码',
            'kind': 'code',
            'codeLanguage': 'dart',
            'codeContent': 'void main() {}',
          },
          <String, dynamic>{
            'title': '关键提醒',
            'kind': 'callout',
            'calloutTone': 'warn',
          },
        ],
      });
      expect(rich.kind, 'metric');
      expect(rich.metricValue, '120');
      expect(rich.metricTarget, '90');
      expect(rich.metricUnit, 'fps');
      expect(rich.children[0].checklistItems, <String>['验证冷启动', '验证帧率']);
      expect(rich.children[1].codeLanguage, 'dart');
      expect(rich.children[1].codeContent, 'void main() {}');
      expect(rich.children[2].calloutTone, 'warn');

      final serialized = rich.toJson();
      final reparsed = AiDraftNode.fromJson(serialized);
      expect(reparsed.kind, 'metric');
      expect(reparsed.children.length, 3);
    });
  });

  group('ChatMessage 与 AiActionProposal 测试', () {
    test('兼容旧版消息 JSON 并支持思考链、来源标签与行动提案往返序列化', () {
      final legacy = ChatMessage.fromJson(const <String, dynamic>{
        'id': 'm1',
        'role': 'user',
        'content': '旧消息',
        'createdAt': '2026-01-01T00:00:00.000Z',
      });
      expect(legacy.reasoning, isNull);
      expect(legacy.modelName, isNull);
      expect(legacy.attachedContextLabels, isEmpty);
      expect(legacy.actionProposal, isNull);

      final rich = ChatMessage(
        id: 'm2',
        role: 'assistant',
        content: '建议拆分 2 个子任务',
        createdAt: DateTime.utc(2026, 5, 1),
        reasoning: '先梳理依赖再拆解',
        modelName: 'deepseek-reasoner',
        attachedContextLabels: const <String>['📄 需求.pdf (6页)', '🖼️ 架构图.png'],
        actionProposal: const AiActionProposal(
          id: 'prop_1',
          summary: '新增 2 个子节点并补充备注',
          addChildren: <AiDraftNode>[
            AiDraftNode(title: '接口定义', isTask: true),
            AiDraftNode(title: '单测补全', isTask: true),
          ],
          appendNote: '已对齐 Wave 1',
          upsertProps: <String, String>{'优先级': 'P0'},
        ),
      );
      final restored = ChatMessage.fromJson(rich.toJson());
      expect(restored.reasoning, '先梳理依赖再拆解');
      expect(restored.modelName, 'deepseek-reasoner');
      expect(restored.attachedContextLabels.length, 2);
      expect(restored.actionProposal?.hasActions, true);
      expect(restored.actionProposal?.addChildren.length, 2);
      expect(restored.actionProposal?.upsertProps['优先级'], 'P0');
      expect(restored.actionProposal?.applied, false);

      final applied = restored.copyWith(
        actionProposal: restored.actionProposal!.copyWith(applied: true),
      );
      expect(applied.actionProposal?.applied, true);
    });
  });

  group('AiDocumentReaderService 文档提取与 Web 降级测试', () {
    test('DOCX 纯 Dart ZIP 正文提取与 XML 实体解码', () {
      final docx = _zipEntries(<String, String>{
        'word/document.xml': '''
<w:document><w:body>
  <w:p><w:r><w:t>项目需求 &amp; 目标</w:t></w:r></w:p>
  <w:p><w:r><w:t>第一阶段：完成 &lt;核心引擎&gt;</w:t></w:r></w:p>
</w:body></w:document>''',
      });
      final text = extractPlainTextFromDocxBytes(docx);
      expect(text, '项目需求 & 目标\n第一阶段：完成 <核心引擎>');

      final truncated = extractPlainTextFromDocxBytes(docx, maxChars: 10);
      expect(truncated, contains('...[已截断'));
    });

    test('PPTX 按页码排序提取全部幻灯片正文', () {
      final pptx = _zipEntries(<String, String>{
        'ppt/slides/slide2.xml':
            '<p:sld><a:p><a:t>第二页：路线图</a:t></a:p><a:p><a:t>里程碑 M2</a:t></a:p></p:sld>',
        'ppt/slides/slide1.xml':
            '<p:sld><a:p><a:t>第一页：概述</a:t></a:p><a:p><a:t>ExMind 升级</a:t></a:p></p:sld>',
      });
      final text = extractPlainTextFromPptxBytes(pptx);
      final p1 = text.indexOf('--- 第 1 页 ---');
      final p2 = text.indexOf('--- 第 2 页 ---');
      expect(p1, greaterThanOrEqualTo(0));
      expect(p2, greaterThan(p1));
      expect(text, contains('ExMind 升级'));
      expect(text, contains('里程碑 M2'));
      expect(countPptxSlides(pptx), 2);
    });

    test('XLSX 共享字符串、工作表名与行列提取', () {
      final xlsx = _zipEntries(<String, String>{
        'xl/workbook.xml':
            '<workbook><sheets><sheet name="预算表" sheetId="1"/></sheets></workbook>',
        'xl/sharedStrings.xml':
            '<sst><si><t>模块</t></si><si><t>成本</t></si><si><t>AI 引擎</t></si></sst>',
        'xl/worksheets/sheet1.xml': '''
<worksheet><sheetData>
  <row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>
  <row r="2"><c r="A2" t="s"><v>2</v></c><c r="B2"><v>1280</v></c></row>
  <row r="3"><c r="A3" t="inlineStr"><is><t>状态</t></is></c><c r="B3" t="b"><v>1</v></c></row>
</sheetData></worksheet>''',
      });
      final text = extractPlainTextFromXlsxBytes(xlsx);
      expect(text, contains('--- 工作表：预算表 ---'));
      expect(text, contains('模块 | 成本'));
      expect(text, contains('AI 引擎 | 1280'));
      expect(text, contains('状态 | TRUE'));
    });

    test('扩展名识别、HTML 清洗与内存文件字节解析', () {
      expect(isTextReadableExtension('.dart'), true);
      expect(isTextReadableExtension('md'), true);
      expect(isTextReadableExtension('pdf'), false);

      const html = '''
<html><head><title>Ignored</title><style>.a{color:red}</style></head>
<body><!-- comment --><script>alert(1)</script>
<h1>ExMind 文档</h1><p>第一段 &amp; 第二段</p><div>结尾</div></body></html>''';
      final cleaned = stripHtmlToReadableText(html);
      expect(cleaned, contains('ExMind 文档'));
      expect(cleaned, contains('第一段 & 第二段'));
      expect(cleaned, isNot(contains('alert(1)')));
      expect(cleaned, isNot(contains('color:red')));

      final txtSource = extractSourceFromMemoryBytes(
        sourceId: 's1',
        nodeId: 'n1',
        fileName: 'notes.md',
        bytes: Uint8List.fromList(utf8.encode('A' * 120)),
        maxChars: 50,
      );
      expect(txtSource?.status, AiReadSourceStatus.truncated);
      expect(txtSource?.textContent, contains('...[已截断'));
    });

    test('Web 端读取本地磁盘路径诚实降级，同时支持缩略图与内存上传解析', () async {
      final webReader = WebAiDocumentReaderService();
      expect(webReader.supportsLocalDiskFiles, false);

      final localFile = await webReader.readFileNodeSource(
        sourceId: 'f1',
        nodeId: 'n1',
        displayName: '需求.pdf',
        localPath: r'C:\docs\需求.pdf',
      );
      expect(localFile.status, AiReadSourceStatus.unavailableOnWeb);
      expect(localFile.note, contains('网页端无法直接读取磁盘文件'));

      final thumbImg = await webReader.readImageNodeSource(
        sourceId: 'i1',
        nodeId: 'n2',
        displayName: '架构图.png',
        thumbnailBase64: 'AAAA',
        thumbnailMime: 'image/png',
      );
      expect(thumbImg.status, AiReadSourceStatus.ready);
      expect(thumbImg.imageDataUrl, 'data:image/png;base64,AAAA');

      final uploaded = await webReader.readUploadedBytes(
        sourceId: 'u1',
        nodeId: 'n3',
        fileName: 'spec.txt',
        bytes: Uint8List.fromList(utf8.encode('网页内存直读成功')),
      );
      expect(uploaded?.status, AiReadSourceStatus.ready);
      expect(uploaded?.textContent, '网页内存直读成功');
    });
  });

  group('HttpAiService 流式、推理强度、多模态与行动提案测试', () {
    test('SSE 流式解析 reasoning_content 与跨分片 <think>...</think> 标签', () async {
      final sseFrames = <String>[
        'data: {"choices":[{"delta":{"reasoning_content":"[API思考]"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"<thi"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"nk>内部推理</thi"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"nk>正式回答前半"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"与后半"}}]}\n\n',
        'data: [DONE]\n\n',
      ];

      final client = MockClient.streaming((request, bodyStream) async {
        final payload =
            jsonDecode(utf8.decode(await bodyStream.toBytes()))
                as Map<String, dynamic>;
        expect(payload['stream'], true);
        expect(payload['reasoning_effort'], 'medium');

        final controller = StreamController<List<int>>();
        scheduleMicrotask(() {
          for (final frame in sseFrames) {
            controller.add(utf8.encode(frame));
          }
          controller.close();
        });
        return http.StreamedResponse(
          controller.stream,
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        );
      });

      final service = HttpAiService(client: client);
      final config = const AiConfig(
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-reasoner',
        reasoningEffort: AiReasoningEffort.medium,
      );

      final chunks = await service
          .streamChatWithNode(
            config,
            contextSummary: '节点上下文',
            history: const <ChatMessage>[],
            userMessage: '分析一下方案',
          )
          .toList();

      final reasoning = chunks.map((c) => c.reasoningDelta).join();
      final content = chunks.map((c) => c.contentDelta).join();
      expect(reasoning, '[API思考]内部推理');
      expect(content, '正式回答前半与后半');
      expect(chunks.last.done, true);
    });

    test('streamChatWithNode 在代理返回 application/json 时优雅降级', () async {
      final client = MockClient.streaming((request, _) async {
        final body = jsonEncode(<String, dynamic>{
          'choices': <Map<String, dynamic>>[
            <String, dynamic>{
              'message': <String, dynamic>{
                'reasoning_content': '代理思考',
                'content': '<think>内联</think>完整答复',
              },
            },
          ],
        });
        return http.StreamedResponse(
          Stream<List<int>>.value(utf8.encode(body)),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final service = HttpAiService(client: client);
      final chunks = await service
          .streamChatWithNode(
            const AiConfig(
              baseUrl: 'https://api.example.com/v1',
              apiKey: 'sk-test',
              model: 'gpt-4o-mini',
            ),
            contextSummary: 'ctx',
            history: const <ChatMessage>[],
            userMessage: '你好',
          )
          .toList();

      expect(chunks.map((c) => c.reasoningDelta).join(), '代理思考内联');
      expect(chunks.map((c) => c.contentDelta).join(), '完整答复');
      expect(chunks.last.done, true);
    });

    test('reasoning_effort 在 HTTP 400 不支持时自动剥离并重试一次（非流式与流式）', () async {
      var calls = 0;
      final recordedBodies = <Map<String, dynamic>>[];

      final client = MockClient((request) async {
        calls++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        recordedBodies.add(body);
        if (calls == 1) {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'error': <String, dynamic>{
                'message': 'Unknown parameter: reasoning_effort',
              },
            }),
            400,
          );
        }
        return http.Response(
          jsonEncode(<String, dynamic>{
            'choices': <Map<String, dynamic>>[
              <String, dynamic>{
                'message': <String, dynamic>{'content': '重试成功'},
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final service = HttpAiService(client: client);
      final reply = await service.chatWithNode(
        const AiConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
          reasoningEffort: AiReasoningEffort.high,
        ),
        contextSummary: 'ctx',
        history: const <ChatMessage>[],
        userMessage: '测试重试',
      );

      expect(reply, '重试成功');
      expect(calls, 2);
      expect(recordedBodies[0]['reasoning_effort'], 'high');
      expect(recordedBodies[1].containsKey('reasoning_effort'), false);

      // 关闭推理强度时根本不附加该字段
      recordedBodies.clear();
      await service.chatWithNode(
        const AiConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'sk-test',
          model: 'deepseek-chat',
          reasoningEffort: AiReasoningEffort.off,
        ),
        contextSummary: 'ctx',
        history: const <ChatMessage>[],
        userMessage: '关闭推理强度',
      );
      expect(recordedBodies.single.containsKey('reasoning_effort'), false);
    });

    test('流式请求在 HTTP 400 不支持 reasoning_effort 时自动剥离重试一次', () async {
      var calls = 0;
      final recordedBodies = <Map<String, dynamic>>[];

      final client = MockClient.streaming((request, bodyStream) async {
        calls++;
        final body = jsonDecode(utf8.decode(await bodyStream.toBytes()))
            as Map<String, dynamic>;
        recordedBodies.add(body);
        if (calls == 1) {
          final err = jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'message': 'Unsupported parameter: reasoning_effort',
            },
          });
          return http.StreamedResponse(
            Stream<List<int>>.value(utf8.encode(err)),
            400,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }
        return http.StreamedResponse(
          Stream<List<int>>.value(
            utf8.encode(
              'data: {"choices":[{"delta":{"content":"流式重试成功"}}]}\n\ndata: [DONE]\n\n',
            ),
          ),
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        );
      });

      final service = HttpAiService(client: client);
      final chunks = await service
          .streamChatWithNode(
            const AiConfig(
              baseUrl: 'https://api.example.com/v1',
              apiKey: 'sk-test',
              model: 'deepseek-chat',
              reasoningEffort: AiReasoningEffort.low,
            ),
            contextSummary: 'ctx',
            history: const <ChatMessage>[],
            userMessage: '流式重试测试',
          )
          .toList();

      expect(calls, 2);
      expect(recordedBodies[0]['reasoning_effort'], 'low');
      expect(recordedBodies[1].containsKey('reasoning_effort'), false);
      expect(chunks.map((c) => c.contentDelta).join(), '流式重试成功');
      expect(chunks.last.done, true);
    });

    test('extractBranchFromDocument 提取富节点分支结构', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'choices': <Map<String, dynamic>>[
              <String, dynamic>{
                'message': <String, dynamic>{
                  'content': jsonEncode(<String, dynamic>{
                    'tasks': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'title': '响应目标',
                        'kind': 'metric',
                        'metricValue': '120',
                        'metricTarget': '100',
                        'metricUnit': 'ms',
                      },
                      <String, dynamic>{
                        'title': '校验清单',
                        'kind': 'checklist',
                        'checklistItems': <String>['检查边界', '补齐日志'],
                      },
                    ],
                  }),
                },
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final service = HttpAiService(client: client);
      final nodes = await service.extractBranchFromDocument(
        const AiConfig(
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'sk-test',
          model: 'gpt-4o-mini',
        ),
        contextSummary: 'PDF 摘要：延迟目标 100ms',
        nodeTitle: '技术方案',
      );
      expect(nodes.length, 2);
      expect(nodes[0].kind, 'metric');
      expect(nodes[0].metricUnit, 'ms');
      expect(nodes[1].kind, 'checklist');
      expect(nodes[1].checklistItems, <String>['检查边界', '补齐日志']);
    });

    test('多模态图片仅在 supportsVision=true 时编码为 image_url 数组', () async {
      final recordedUserContents = <Object?>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final msgs = body['messages'] as List<dynamic>;
        recordedUserContents.add((msgs.last as Map<String, dynamic>)['content']);
        return http.Response(
          jsonEncode(<String, dynamic>{
            'choices': <Map<String, dynamic>>[
              <String, dynamic>{
                'message': <String, dynamic>{'content': '收到'},
              },
            ],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final service = HttpAiService(client: client);
      const images = <AiImageAttachment>[
        AiImageAttachment(
          label: '草图.png',
          dataUrl: 'data:image/png;base64,iVBORw==',
          nodeId: 'n1',
        ),
      ];

      final visionConfig = const AiConfig().upsertProvider(
        const AiProviderProfile(
          id: 'vis',
          name: 'Vision',
          baseUrl: 'https://api.example.com/v1',
          apiKey: 'sk-vis',
          models: <AiModelEntry>[
            AiModelEntry(id: 'gpt-4o', supportsVision: true),
            AiModelEntry(id: 'text-only', supportsVision: false),
          ],
        ),
        activate: true,
      );

      await service.chatWithNodeMultimodal(
        visionConfig,
        contextSummary: 'ctx',
        history: const <ChatMessage>[],
        userMessage: '看图说话',
        images: images,
      );
      await service.chatWithNodeMultimodal(
        visionConfig.selectModel('vis', 'text-only'),
        contextSummary: 'ctx',
        history: const <ChatMessage>[],
        userMessage: '纯文本降级',
        images: images,
      );

      expect(recordedUserContents[0], isA<List<dynamic>>());
      final list = recordedUserContents[0] as List<dynamic>;
      expect((list[0] as Map<String, dynamic>)['type'], 'text');
      expect((list[1] as Map<String, dynamic>)['type'], 'image_url');
      expect(
        ((list[1] as Map<String, dynamic>)['image_url']
            as Map<String, dynamic>)['url'],
        'data:image/png;base64,iVBORw==',
      );
      expect(recordedUserContents[1], '纯文本降级');
    });

    test('fetchAvailableModels 调用 /models 并去重排序', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.toString(), 'https://api.example.com/v1/models');
        expect(request.headers['Authorization'], 'Bearer sk-models');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'data': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'gpt-4o'},
              <String, dynamic>{'id': 'deepseek-chat'},
              <String, dynamic>{'id': 'gpt-4o'},
            ],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });

      final service = HttpAiService(client: client);
      final ids = await service.fetchAvailableModels(
        const AiConfig(
          baseUrl: 'https://api.example.com/v1/chat/completions',
          apiKey: 'sk-models',
        ),
      );
      expect(ids, <String>['deepseek-chat', 'gpt-4o']);
    });

    test('parseAiActionProposalFromReply 提取并剥离 exmind-action 代码块', () {
      const reply = '''
建议按以下两步推进：
- 定义协议
- 补齐测试

```exmind-action
{"summary":"新增 2 个子节点","addChildren":[{"title":"定义协议","isTask":true},{"title":"补齐测试","isTask":true}],"appendNote":"Wave 1 完成"}
```
''';
      final parsed = parseAiActionProposalFromReply(reply);
      expect(parsed.cleanText, contains('建议按以下两步推进'));
      expect(parsed.cleanText, isNot(contains('exmind-action')));
      expect(parsed.proposal, isNotNull);
      expect(parsed.proposal!.summary, '新增 2 个子节点');
      expect(parsed.proposal!.addChildren.length, 2);
      expect(parsed.proposal!.appendNote, 'Wave 1 完成');

      const broken = '正文\n```exmind-action\n{not-json}\n```';
      final brokenRes = parseAiActionProposalFromReply(broken);
      expect(brokenRes.proposal, isNull);
      expect(brokenRes.cleanText, broken);
    });

    test('AiCancellationToken 中断正在进行的 SSE 流', () async {
      final upstream = StreamController<List<int>>();
      var upstreamCancelled = false;
      upstream.onCancel = () {
        upstreamCancelled = true;
      };

      final client = MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          upstream.stream,
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        );
      });

      final service = HttpAiService(client: client);
      final token = AiCancellationToken();
      final collected = <AiStreamChunk>[];
      final streamDone = Completer<void>();

      service
          .streamChatWithNode(
            const AiConfig(
              baseUrl: 'https://api.example.com/v1',
              apiKey: 'sk-test',
              model: 'deepseek-chat',
            ),
            contextSummary: 'ctx',
            history: const <ChatMessage>[],
            userMessage: '长回复',
            cancelToken: token,
          )
          .listen(
            collected.add,
            onDone: () {
              if (!streamDone.isCompleted) streamDone.complete();
            },
          );

      upstream.add(
        utf8.encode('data: {"choices":[{"delta":{"content":"第一段"}}]}\n\n'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      token.cancel();
      await streamDone.future.timeout(const Duration(seconds: 2));

      expect(collected.map((c) => c.contentDelta).join(), '第一段');
      expect(upstreamCancelled, true);
    });

    test('streamChatWithNode 订阅取消时立即中止上游流且无挂起泄漏', () async {
      final upstream = StreamController<List<int>>();
      final upstreamCancelled = Completer<void>();
      upstream.onCancel = () {
        if (!upstreamCancelled.isCompleted) upstreamCancelled.complete();
      };

      final client = MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          upstream.stream,
          200,
          headers: const <String, String>{
            'content-type': 'text/event-stream; charset=utf-8',
          },
        );
      });

      final service = HttpAiService(client: client);
      final received = <String>[];
      final sub = service
          .streamChatWithNode(
            const AiConfig(
              baseUrl: 'https://api.example.com/v1',
              apiKey: 'sk-test',
              model: 'deepseek-chat',
            ),
            contextSummary: 'ctx',
            history: const <ChatMessage>[],
            userMessage: '长输出',
          )
          .listen((chunk) => received.add(chunk.contentDelta));

      upstream.add(
        utf8.encode('data: {"choices":[{"delta":{"content":"首块"}}]}\n\n'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel().timeout(const Duration(seconds: 2));
      await upstreamCancelled.future.timeout(const Duration(seconds: 2));
      expect(received.join(), '首块');
    });
  });

  group('IoAiDocumentReaderService SSRF 地址拦截测试', () {
    test('拦截本机、私网、链路本地与 IPv4 映射地址，放行公网地址', () {
      expect(
        IoAiDocumentReaderService.isBlockedAddress(InternetAddress('127.0.0.1')),
        true,
      );
      expect(
        IoAiDocumentReaderService.isBlockedAddress(InternetAddress('10.0.0.1')),
        true,
      );
      expect(
        IoAiDocumentReaderService.isBlockedAddress(
          InternetAddress('169.254.169.254'),
        ),
        true,
      );
      expect(
        IoAiDocumentReaderService.isBlockedAddress(InternetAddress('::1')),
        true,
      );
      expect(
        IoAiDocumentReaderService.isBlockedAddress(
          InternetAddress('::ffff:127.0.0.1'),
        ),
        true,
      );
      expect(
        IoAiDocumentReaderService.isBlockedAddress(
          InternetAddress('93.184.216.34'),
        ),
        false,
      );
    });

    test('readWebLinkText 直接拦截指向本机回环地址的请求', () async {
      final reader = IoAiDocumentReaderService();
      final res = await reader.readWebLinkText(
        sourceId: 'src_loopback',
        nodeId: 'root',
        url: 'http://127.0.0.1:47831/health',
      );
      expect(res.status, AiReadSourceStatus.error);
      expect(res.note, isNotEmpty);
    });
  });
}
