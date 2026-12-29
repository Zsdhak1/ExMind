import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/node_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);


  final Map<String, SavedDeliverableReport> _reports =
      <String, SavedDeliverableReport>{};

  @override
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final list = _reports.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    _reports[report.id] = report;
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    _reports.remove(reportId);
  }

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

void main() {
  group('Markdown 解析与测高', () {
    test('正确解析标题、行内样式、列表、待办、引用和代码块', () {
      const sample = '''# 一级标题
普通文字 **粗体** *斜体* ~~删除~~ ==高亮== `code` [官网](https://example.com)
- 无序项
1. 有序项
- [x] 已完成待办
- [ ] 未完成待办
> 引用说明
```dart
final a = 1;
```
未闭合 **保持原样''';

      final blocks = parseNodeMarkdown(sample);
      expect(blocks[0].type, MdBlockType.heading);
      expect(blocks[0].level, 1);

      final inline = blocks[1].segments;
      expect(inline.any((s) => s.bold && s.text == '粗体'), true);
      expect(inline.any((s) => s.italic && s.text == '斜体'), true);
      expect(inline.any((s) => s.strikethrough && s.text == '删除'), true);
      expect(inline.any((s) => s.highlight && s.text == '高亮'), true);
      expect(inline.any((s) => s.code && s.text == 'code'), true);
      expect(
        inline.any((s) => s.linkUrl == 'https://example.com' && s.text == '官网'),
        true,
      );

      expect(blocks[2].type, MdBlockType.bullet);
      expect(blocks[3].type, MdBlockType.ordered);
      expect(blocks[3].marker, '1.');
      expect(blocks[4].type, MdBlockType.task);
      expect(blocks[4].checked, true);
      expect(blocks[5].type, MdBlockType.task);
      expect(blocks[5].checked, false);
      expect(blocks[6].type, MdBlockType.quote);
      expect(blocks[7].type, MdBlockType.codeBlock);
      expect(blocks[7].codeLines, ['final a = 1;']);
      expect(blocks[8].type, MdBlockType.paragraph);
      expect(blocks[8].segments.map((e) => e.text).join(), '未闭合 **保持原样');
    });

    test('extractPlainFirstLine 会去掉标题井号并提取首行', () {
      expect(extractPlainFirstLine('\n## ExMind **核心**\n第二行'), 'ExMind **核心**');
    });

    test('多行 Markdown 与代码块高度严格高于单行，且排版零重叠', () {
      final single = measureNodeMarkdown(
        '普通单行节点',
        maxTextWidth: 240,
        baseFontSize: 13.5,
        baseWeight: FontWeight.w500,
      );
      final multi = measureNodeMarkdown(
        '## 方案对比\n- **快速**：零依赖\n- [x] 已验证\n```dart\nprint(1);\n```',
        maxTextWidth: 240,
        baseFontSize: 13.5,
        baseWeight: FontWeight.w500,
      );
      expect(multi.height, greaterThan(single.height * 2));

      final base = MindMapProject.createStarter();
      final nodes = Map.of(base.nodes);
      nodes['stage_1'] = nodes['stage_1']!.copyWith(
        title: '## 阶段一\n- **核心**：画布\n- `Markdown` 渲染',
      );
      final layout = const TreeLayoutEngine().compute(base.copyWith(nodes: nodes));

      final entries = layout.nodeRects.entries.toList();
      for (var i = 0; i < entries.length; i++) {
        for (var j = i + 1; j < entries.length; j++) {
          expect(
            entries[i].value.overlaps(entries[j].value),
            false,
            reason: '${entries[i].key} 不应与 ${entries[j].key} 重叠',
          );
        }
      }
      expect(
        layout.nodeRects['stage_1']!.height,
        greaterThan(layout.nodeRects['stage_2']!.height),
      );
    });

    test('支持 GFM 表格、词内下划线保护、反斜杠转义、多反引号、HTML 标签、连续引用、Setext、自动/裸链接与纯文本清洗', () {
      const richMd = '''主标题
===

包含 `cmd_id` 和 arm64_v8a 与 custom_control_data，以及 _斜体文本_。
转义符号：\\*字面\\* 和 \\`反引号\\` 与 ``含 ` 反引号``。
组合：**粗 *斜*** 与 **粗 `code**` 尾** 与 [**加粗链接**](https://example.com/wiki_(v1)) 与 <https://exmind.hljup.cn> 与 https://github.com/Zsdhak1/ExMind。
图片：![结构图](https://example.com/a.png) 和 HTML <strong>加粗</strong> <code>fn()</code> <del>删除</del> <mark>标注</mark> 第一行<br>第二行。

| 指令 | 频率 | 对齐值 | 说明 |
|:---|:---:|---:|---|
| `CustomControl` | 75Hz | 0x0311 | 含 \\| 转义与 `a|b` |
| `CustomByteBlock` | 50Hz | 0x0310 | 上下行测试 |

> 第一行引用
> - 引用内列表
> > 嵌套引用

~~~dart
final x = 1;
~~~
- - -
	- Tab 缩进子项
10. 第十项有序列表
''';
      final blocks = parseNodeMarkdown(richMd);
      expect(blocks[0].type, MdBlockType.heading);
      expect(blocks[0].level, 1);

      // 词内下划线保护 + 斜体正常解析
      final p1Text = blocks[1].segments.map((s) => s.text).join();
      expect(p1Text, contains('arm64_v8a'));
      expect(p1Text, contains('custom_control_data'));
      expect(
        blocks[1].segments.any((s) => s.italic && s.text == '斜体文本'),
        isTrue,
      );
      expect(
        blocks[1].segments.any((s) => s.italic && s.text.contains('v8a')),
        isFalse,
      );

      // 反斜杠转义 + 多反引号代码
      expect(blocks[2].segments.any((s) => s.text.contains('*字面*')), isTrue);
      expect(blocks[2].segments.any((s) => s.text.contains('`反引号`')), isTrue);
      expect(
        blocks[2].segments.any((s) => s.code && s.text == '含 ` 反引号'),
        isTrue,
      );

      // 嵌套粗斜、代码内含 ** 不提前闭合、括号平衡链接与自动/裸链接
      expect(
        blocks[3].segments.any((s) => s.bold && s.italic && s.text == '斜'),
        isTrue,
      );
      expect(
        blocks[3].segments.any((s) => s.bold && s.code && s.text == 'code**'),
        isTrue,
      );
      expect(
        blocks[3].segments.any(
              (s) =>
                  s.bold &&
                  s.text == '加粗链接' &&
                  s.linkUrl == 'https://example.com/wiki_(v1)',
            ),
        isTrue,
      );
      expect(
        blocks[3].segments.any(
              (s) => s.linkUrl == 'https://exmind.hljup.cn',
            ),
        isTrue,
      );
      expect(
        blocks[3].segments.any(
              (s) => s.linkUrl == 'https://github.com/Zsdhak1/ExMind',
            ),
        isTrue,
      );

      // 图片与行内 HTML
      expect(
        blocks[4].segments.any(
              (s) => s.isImage && s.text == '结构图',
            ),
        isTrue,
      );
      expect(blocks[4].segments.any((s) => s.bold && s.text == '加粗'), isTrue);
      expect(blocks[4].segments.any((s) => s.code && s.text == 'fn()'), isTrue);
      expect(
        blocks[4].segments.any((s) => s.strikethrough && s.text == '删除'),
        isTrue,
      );
      expect(
        blocks[4].segments.any((s) => s.highlight && s.text == '标注'),
        isTrue,
      );
      expect(blocks[4].segments.map((s) => s.text).join(), contains('第一行\n第二行'));

      // GFM 表格（对齐 + 转义管道 + 代码内管道）
      final table = blocks.firstWhere((b) => b.type == MdBlockType.table);
      expect(table.hasTopGap, isTrue);
      expect(table.tableHeaders.length, 4);
      expect(table.tableAlignments, <TextAlign>[
        TextAlign.left,
        TextAlign.center,
        TextAlign.right,
        TextAlign.left,
      ]);
      expect(table.tableRows.length, 2);
      final row0Col3 = table.tableRows[0][3].map((s) => s.text).join();
      expect(row0Col3, contains('|'));
      expect(row0Col3, contains('a|b'));

      // 连续引用合并 + 嵌套
      final quote = blocks.firstWhere((b) => b.type == MdBlockType.quote);
      expect(quote.children.length, 3);
      expect(quote.children[1].type, MdBlockType.bullet);
      expect(quote.children[2].type, MdBlockType.quote);

      // ~~~ 代码块、spaced divider、Tab 缩进与 10. 有序项
      final codeBlock =
          blocks.firstWhere((b) => b.type == MdBlockType.codeBlock);
      expect(codeBlock.language, 'dart');
      expect(codeBlock.codeLines, <String>['final x = 1;']);
      expect(blocks.any((b) => b.type == MdBlockType.divider), isTrue);
      final tabBullet = blocks.firstWhere((b) => b.type == MdBlockType.bullet);
      expect(tabBullet.level, 1);
      final ordered10 = blocks.firstWhere((b) => b.type == MdBlockType.ordered);
      expect(ordered10.marker, '10.');

      // 纯文本清洗不含原始标记符号
      final plain = stripMarkdownToPlainText(
        '## 标题\n- **要点** `cmd_id`\n| A | B |\n|---|---|\n| 1 | 2 |',
      );
      expect(plain, isNot(contains('##')));
      expect(plain, isNot(contains('**')));
      expect(plain, isNot(contains('|---|')));
      expect(plain, contains('标题'));
      expect(plain, contains('要点'));
      expect(plain, contains('cmd_id'));

      // 带表格备注的节点自动排版零重叠
      final proj = MindMapProject.createStarter();
      final tableNote =
          '| 指令 | 频率 |\n|:---|:---:|\n| `CustomControl` | 75Hz |\n| `CustomByteBlock` | 50Hz |';
      final modified = proj.copyWith(
        nodes: <String, MindNode>{
          ...proj.nodes,
          'stage_1': proj.nodes['stage_1']!.copyWith(
            note: tableNote,
            isNoteExpanded: true,
          ),
        },
      );
      final tableLayout = const TreeLayoutEngine().compute(modified);
      final rectEntries = tableLayout.nodeRects.entries.toList();
      for (var i = 0; i < rectEntries.length; i++) {
        for (var j = i + 1; j < rectEntries.length; j++) {
          expect(
            rectEntries[i].value.overlaps(rectEntries[j].value),
            isFalse,
            reason: '${rectEntries[i].key} 不应与 ${rectEntries[j].key} 重叠',
          );
        }
      }
    });

    testWidgets('MarkdownNodeContent 宽表格窄容器零溢出、链接点击回调与可选复制', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? tappedUrl;
      const sample = '''
## 协议字段表
| 字段名 | 协议编号 | 频率与说明 |
|:---|:---:|:---|
| `CustomControl` | `0x0311` | 75Hz 上行控制指令，包含超长说明文字以验证换行与横向滚动 |
| `cmd_id` | `0x0310` | 50Hz 下行数据块 |

点击访问 [ExMind 仓库](https://github.com/Zsdhak1/ExMind)
''';
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: AetherTheme(
            data: AetherThemeData(brightness: Brightness.dark),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 280,
                  child: MarkdownNodeContent(
                    source: sample,
                    baseStyle: const TextStyle(
                      fontSize: 12.5,
                      color: Colors.white,
                    ),
                    accentColor: const Color(0xFF60A5FA),
                    selectable: true,
                    onTapLink: (url) => tappedUrl = url,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Table), findsOneWidget);
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(
        find.textContaining('CustomControl', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('cmd_id', findRichText: true),
        findsOneWidget,
      );
      expect(tappedUrl, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('XMind 分支配色与样式同步', () {
    test('一级分支自动分配不同彩虹色，子节点默认继承所属分支色且支持显式覆盖', () {
      final base = MindMapProject.createStarter();
      const rootColor = Color(0xFF111827);

      final c1 = NodePalette.resolveBranchColor(base, 'stage_1', rootColor);
      final c2 = NodePalette.resolveBranchColor(base, 'stage_2', rootColor);
      final c1Child = NodePalette.resolveBranchColor(base, 's1_t1', rootColor);
      expect(c1, isNot(equals(c2)));
      expect(c1Child, equals(c1));

      final nodes = Map.of(base.nodes);
      nodes['stage_1'] = nodes['stage_1']!.copyWith(
        style: const NodeStyle(accentColorHex: '#E11D48'),
      );
      final updated = base.copyWith(nodes: nodes);
      expect(
        NodePalette.resolveBranchColor(updated, 's1_t1', rootColor),
        const Color(0xFFE11D48),
      );
    });

    test('样式同步到子分支保留各子节点 Emoji 且支持一步撤销与恢复默认', () async {
      final controller = MindMapController(storage: _MemStorage());
      addTearDown(controller.dispose);
      await controller.initialize();

      controller.updateNodeStyle(
        's1_t1',
        (s) => s.copyWith(emoji: '🚀'),
      );
      controller.updateNodeStyle(
        'stage_1',
        (s) => s.copyWith(
          variant: NodeCardVariant.minimalUnderline,
          accentColorHex: '#0D9488',
          edgeStyle: EdgeStyle.orthogonal,
          emoji: '🎯',
        ),
      );

      controller.applyStyleToSubtree('stage_1');
      final child = controller.activeProject!.nodes['s1_t1']!;
      expect(child.style.variant, NodeCardVariant.minimalUnderline);
      expect(child.style.accentColorHex, '#0D9488');
      expect(child.style.edgeStyle, EdgeStyle.orthogonal);
      expect(child.style.emoji, '🚀'); // 保留自身 Emoji

      controller.undo();
      expect(
        controller.activeProject!.nodes['s1_t1']!.style.variant,
        isNull,
      );

      controller.resetNodeStyle('stage_1');
      expect(controller.activeProject!.nodes['stage_1']!.style.isEmpty, true);
    });

    test('<u>下划线</u> 解析与 B/I/S/U 双向 Markdown 联动', () {
      final segs = parseInlineMarkdown('普通 <u>**粗下划线**</u> ***粗斜***');
      expect(segs.any((s) => s.underline && s.bold && s.text == '粗下划线'), true);
      expect(segs.any((s) => s.bold && s.italic && s.text == '粗斜'), true);

      // 保留标题/列表/待办块前缀
      const raw = '## 标题\n- 要点\n- [ ] 待办';
      final bolded = toggleMarkdownFormat(raw, MdInlineFormat.bold);
      expect(bolded, '## **标题**\n- **要点**\n- [ ] **待办**');
      expect(isMarkdownFormatActive(bolded, MdInlineFormat.bold), true);
      expect(isMarkdownFormatActive(bolded, MdInlineFormat.italic), false);

      final italicOnBold = toggleMarkdownFormat(bolded, MdInlineFormat.italic);
      expect(italicOnBold, '## ***标题***\n- ***要点***\n- [ ] ***待办***');
      expect(isMarkdownFormatActive(italicOnBold, MdInlineFormat.italic), true);

      final backToBold = toggleMarkdownFormat(italicOnBold, MdInlineFormat.italic);
      expect(backToBold, bolded);

      final unbolded = toggleMarkdownFormat(backToBold, MdInlineFormat.bold);
      expect(unbolded, raw);

      final underlined = toggleMarkdownFormat('重点', MdInlineFormat.underline);
      expect(underlined, '<u>重点</u>');
      expect(toggleMarkdownFormat(underlined, MdInlineFormat.underline), '重点');
    });

    test('编号格式化、并列编号应用、语义预设与画布配置均正常工作', () async {
      expect(NodePalette.formatNumber(NodeNumberingStyle.decimal, 1), '1.');
      expect(NodePalette.formatNumber(NodeNumberingStyle.upperAlpha, 2), 'B.');
      expect(NodePalette.formatNumber(NodeNumberingStyle.lowerAlpha, 3), 'c.');
      expect(NodePalette.formatNumber(NodeNumberingStyle.roman, 4), 'IV.');
      expect(NodePalette.formatNumber(NodeNumberingStyle.roman, 9), 'IX.');

      final controller = MindMapController(storage: _MemStorage());
      addTearDown(controller.dispose);
      await controller.initialize();

      controller.updateNodeStyle(
        'stage_1',
        (s) => s.copyWith(numberingStyle: NodeNumberingStyle.roman),
      );
      controller.applyNumberingToSiblings('stage_1');
      expect(
        controller.activeProject!.nodes['stage_2']!.style.numberingStyle,
        NodeNumberingStyle.roman,
      );
      expect(
        controller.activeProject!.nodes['stage_3']!.style.numberingStyle,
        NodeNumberingStyle.roman,
      );

      // “删去”预设会同步添加删除线 Markdown，“默认”会恢复
      controller.applyTopicQuickPreset('s1_t3', TopicQuickPreset.crossedOut);
      expect(
        isMarkdownFormatActive(
          controller.activeProject!.nodes['s1_t3']!.title,
          MdInlineFormat.strikethrough,
        ),
        true,
      );
      controller.applyTopicQuickPreset('s1_t3', TopicQuickPreset.defaultStyle);
      expect(
        isMarkdownFormatActive(
          controller.activeProject!.nodes['s1_t3']!.title,
          MdInlineFormat.strikethrough,
        ),
        false,
      );
      expect(controller.activeProject!.nodes['s1_t3']!.style.isEmpty, true);

      // 切换配色方案并校验 JSON 往返
      controller.applyColorScheme('mint');
      controller.updateCanvasStyle(
        (c) => c.copyWith(
          structure: MapStructure.orgChart,
          showGrid: false,
          compactLayout: true,
          uniformSiblingWidth: true,
          showAllNotes: true,
        ),
      );
      final restored = MindMapProject.fromJson(controller.activeProject!.toJson());
      expect(restored.canvasStyle.colorSchemeId, 'mint');
      expect(restored.canvasStyle.structure, MapStructure.orgChart);
      expect(restored.canvasStyle.showGrid, false);
      expect(restored.canvasStyle.compactLayout, true);
      expect(restored.canvasStyle.uniformSiblingWidth, true);
      expect(restored.canvasStyle.showAllNotes, true);
    });
  });
}
