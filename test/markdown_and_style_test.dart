import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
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
