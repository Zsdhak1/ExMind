import 'dart:convert';
import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:archive/archive.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/services/mind_map_io_codec.dart';
import 'package:exmind/services/mind_map_pdf_exporter.dart';
import 'package:exmind/services/mind_map_svg_exporter.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/import_export_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

MindMapProject _buildRichMultiSheetProject() {
  // Sheet 1: All 8 NodeKind payloads + annotations + ink strokes + XML special chars
  final s1Nodes = <String, MindNode>{
    's1_root': MindNode(
      id: 's1_root',
      title: '架构总览 <Core & "Design">',
      childrenIds: <String>[
        's1_topic',
        's1_link',
        's1_checklist',
        's1_code',
        's1_metric',
        's1_callout',
        's1_image',
        's1_file',
        's1_float',
      ],
    ),
    's1_topic': MindNode(
      id: 's1_topic',
      parentId: 's1_root',
      title: '常规主题 <script>alert("xss")</script>',
      note: '第一行备注 & 符号\n第二行备注',
      isTask: true,
      isDone: true,
      childrenIds: <String>['s1_topic_child'],
    ),
    's1_topic_child': MindNode(
      id: 's1_topic_child',
      parentId: 's1_topic',
      title: '子任务',
      isTask: true,
      isDone: false,
      isDeliverable: true,
    ),
    's1_link': MindNode(
      id: 's1_link',
      parentId: 's1_root',
      title: '官方文档',
      kind: NodeKind.link,
      payload: NodePayload(
        linkUrl: 'https://example.com/docs?a=1&b=2',
        linkDomain: 'example.com',
        linkDescription: '核心 API 参考手册',
      ),
    ),
    's1_checklist': MindNode(
      id: 's1_checklist',
      parentId: 's1_root',
      title: '上线检查清单',
      kind: NodeKind.checklist,
      payload: NodePayload(
        checklistItems: const <NodeChecklistItem>[
          NodeChecklistItem(id: 'c1', text: '通过单元测试', isDone: true),
          NodeChecklistItem(id: 'c2', text: '核对灰度配置', isDone: false),
        ],
      ),
    ),
    's1_code': MindNode(
      id: 's1_code',
      parentId: 's1_root',
      title: '布局入口代码',
      kind: NodeKind.code,
      payload: NodePayload(
        codeLanguage: 'dart',
        codeContent: 'void main() {\n  print("Hello & <ExMind>");\n}',
      ),
    ),
    's1_metric': MindNode(
      id: 's1_metric',
      parentId: 's1_root',
      title: '矢量导出耗时',
      kind: NodeKind.metric,
      payload: NodePayload(
        metricValue: '18',
        metricTarget: '50',
        metricUnit: 'ms',
        metricProgress: 0.72,
      ),
    ),
    's1_callout': MindNode(
      id: 's1_callout',
      parentId: 's1_root',
      title: '关键架构决策',
      note: '纯世界坐标矢量渲染，绕过纹理尺寸上限',
      kind: NodeKind.callout,
      payload: NodePayload(calloutTone: 'warning'),
    ),
    's1_image': MindNode(
      id: 's1_image',
      parentId: 's1_root',
      title: '系统拓扑图',
      kind: NodeKind.image,
      payload: NodePayload(
        imageWebUrl: 'https://example.com/assets/topology.png',
        thumbnailBase64: 'SHOULD_NOT_BE_EMBEDDED_IN_MARKDOWN',
      ),
    ),
    's1_file': MindNode(
      id: 's1_file',
      parentId: 's1_root',
      title: '设计说明书',
      kind: NodeKind.file,
      payload: NodePayload(
        fileRef: const AttachmentRef(
          id: 'att_1',
          name: 'architecture-spec.pdf',
          localPath: '/docs/architecture-spec.pdf',
          mimeType: 'application/pdf',
        ),
        onlineViewUrl: 'https://example.com/files/architecture-spec.pdf',
        fileSizeBytes: 204800,
      ),
    ),
    's1_float': MindNode(
      id: 's1_float',
      parentId: 's1_root',
      title: '自由浮动便签',
      freePosition: const Offset(420, -180),
      style: const NodeStyle(edgeStyle: EdgeStyle.none),
    ),
  };

  final sheet1 = MindCanvasSheet(
    id: 'sheet_arch',
    title: '系统架构',
    rootNodeId: 's1_root',
    nodes: s1Nodes,
    relationships: const <MindRelationship>[
      MindRelationship(
        id: 'rel_1',
        sourceNodeId: 's1_topic',
        targetNodeId: 's1_metric',
        label: '性能约束',
      ),
    ],
    boundaries: <MindBoundary>[
      MindBoundary(
        id: 'bnd_1',
        nodeIds: const <String>['s1_topic', 's1_link'],
        title: '核心模块',
      ),
    ],
    summaries: <MindSummary>[
      MindSummary(
        id: 'sum_1',
        parentId: 's1_root',
        childIds: const <String>['s1_code', 's1_metric'],
        title: '工程指标汇总',
      ),
    ],
    inkStrokes: <MindInkStroke>[
      MindInkStroke(
        id: 'ink_1',
        points: const <InkPoint>[
          InkPoint(10, 10),
          InkPoint(60, 45),
          InkPoint(120, 20),
        ],
        colorHex: '#EF4444',
        strokeWidth: 3.0,
      ),
    ],
  );

  // Sheet 2: Product Roadmap
  final sheet2 = MindCanvasSheet(
    id: 'sheet_roadmap',
    title: '研发排期',
    rootNodeId: 's2_root',
    canvasStyle: const CanvasStyle(structure: MapStructure.orgChart),
    nodes: <String, MindNode>{
      's2_root': MindNode(
        id: 's2_root',
        title: 'Q3 里程碑',
        childrenIds: <String>['s2_m1', 's2_m2'],
      ),
      's2_m1': MindNode(
        id: 's2_m1',
        parentId: 's2_root',
        title: '矢量导出引擎',
        isTask: true,
        isDone: true,
      ),
      's2_m2': MindNode(
        id: 's2_m2',
        parentId: 's2_root',
        title: '多画布格式互通',
        isTask: true,
        isDone: false,
      ),
    },
  );

  // Sheet 3: Risk Matrix
  final sheet3 = MindCanvasSheet(
    id: 'sheet_risk',
    title: '风险清单',
    rootNodeId: 's3_root',
    canvasStyle: const CanvasStyle(structure: MapStructure.logicRight),
    nodes: <String, MindNode>{
      's3_root': MindNode(
        id: 's3_root',
        title: '潜在风险与预案',
        childrenIds: <String>['s3_r1'],
      ),
      's3_r1': MindNode(
        id: 's3_r1',
        parentId: 's3_root',
        title: '超大导图导出内存抖动',
        kind: NodeKind.callout,
        note: '使用纯矢量流式输出避免光栅化 OOM',
        payload: NodePayload(calloutTone: 'danger'),
      ),
    },
  );

  return MindMapProject(
    id: 'proj_multisheet_1',
    name: 'ExMind 全链路规范',
    rootNodeId: sheet1.rootNodeId,
    nodes: sheet1.nodes,
    relationships: sheet1.relationships,
    boundaries: sheet1.boundaries,
    summaries: sheet1.summaries,
    inkStrokes: sheet1.inkStrokes,
    sheets: <MindCanvasSheet>[sheet1, sheet2, sheet3],
    activeSheetId: sheet1.id,
  );
}

/// 构造宽度超过 6000px 的巨型深层导图，验证矢量无损导出与 PDF 多页平铺。
MindMapProject _buildHugeWideProject() {
  final nodes = <String, MindNode>{};
  const depth = 22;
  for (var i = 0; i < depth; i++) {
    final id = 'chain_$i';
    final parentId = i == 0 ? null : 'chain_${i - 1}';
    final children = <String>[];
    if (i + 1 < depth) {
      children.add('chain_${i + 1}');
    }
    if (i > 0 && i % 4 == 0) {
      final leafId = 'branch_$i';
      children.add(leafId);
      nodes[leafId] = MindNode(
        id: leafId,
        parentId: id,
        title: '长分支说明节点 #$i — 支持中文与 English 混合排版',
      );
    }
    nodes[id] = MindNode(
      id: id,
      parentId: parentId,
      title: '超宽链路第 $i 层节点 · Vector Export Pipeline Node #$i',
      childrenIds: children,
    );
  }
  return MindMapProject(
    id: 'proj_huge_6000px',
    name: '超宽巨型导图（>6000px）',
    rootNodeId: 'chain_0',
    canvasStyle: const CanvasStyle(structure: MapStructure.logicRight),
    nodes: nodes,
  );
}

void main() {
  group('1. 纯 Dart 矢量 SVG 1.1 导出测试', () {
    test('导出包含全部标注、手绘墨迹与特殊字符转义的合法 SVG 1.1', () {
      final project = _buildRichMultiSheetProject();
      final svg = MindMapSvgExporter.exportProjectToSvg(
        project,
        options: const SvgExportOptions(exportAllSheets: false),
      );

      expect(svg, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(
        svg,
        contains('<svg xmlns="http://www.w3.org/2000/svg" version="1.1"'),
      );
      expect(svg, endsWith('</svg>\n'));

      // 严格 XML 转义，禁止原始 <script> 或未转义 &（长标题自动折行时同样逐行转义）
      expect(svg, isNot(contains('<script>')));
      expect(
        svg,
        contains('&lt;script&gt;alert(&quot;xss&quot;)'),
      );
      expect(svg, contains('script&gt;'));
      expect(svg, contains('&lt;Core &amp; &quot;Design&quot;&gt;'));

      // 标注三件套与墨迹层均应出现在矢量输出中
      expect(svg, contains('核心模块'));
      expect(svg, contains('工程指标汇总'));
      expect(svg, contains('性能约束'));
      expect(svg, contains('class="ink-strokes"'));
      expect(svg, contains('#EF4444'));
    });

    test('支持多画布导出与 >6000px 超宽导图无损世界坐标输出', () {
      final multi = _buildRichMultiSheetProject();
      final multiSvg = MindMapSvgExporter.exportProjectToSvg(
        multi,
        options: const SvgExportOptions(exportAllSheets: true),
      );
      expect(multiSvg, contains('系统架构'));
      expect(multiSvg, contains('研发排期'));
      expect(multiSvg, contains('风险清单'));

      final huge = _buildHugeWideProject();
      final layout = const TreeLayoutEngine().compute(huge);
      expect(layout.bounds.width, greaterThan(6000.0));

      final hugeSvg = MindMapSvgExporter.exportProjectToSvg(
        huge,
        activeSheetLayout: layout,
      );
      final viewBoxMatch =
          RegExp(r'viewBox="0 0 ([0-9.]+) ([0-9.]+)"').firstMatch(hugeSvg);
      expect(viewBoxMatch, isNotNull);
      final vbWidth = double.parse(viewBoxMatch!.group(1)!);
      expect(vbWidth, greaterThan(6000.0));
      expect(hugeSvg, contains('超宽链路第 21 层节点'));
    });
  });

  group('2. 纯 Dart 矢量 PDF 1.4 导出测试（含 CJK 字体嵌入与多页平铺）', () {
    test('嵌入 MiSans TrueType 字体并支持单页自适应与多画布输出', () {
      final regularBytes =
          File('assets/fonts/MiSans-Regular.subset.ttf').readAsBytesSync();
      final semiboldBytes =
          File('assets/fonts/MiSans-Semibold.subset.ttf').readAsBytesSync();
      final project = _buildRichMultiSheetProject();

      final result = MindMapPdfExporter.exportProjectToPdf(
        project,
        options: PdfExportOptions(
          pageFormat: PdfPageFormat.a4,
          orientation: PdfPageOrientation.landscape,
          paginationMode: PdfPaginationMode.fitToPage,
          marginPt: 40.0,
          exportAllSheets: true,
          regularFontBytes: regularBytes,
          semiboldFontBytes: semiboldBytes,
        ),
      );

      expect(result.sheetCount, 3);
      expect(result.pageCount, 3);
      expect(result.bytes.length, greaterThan(10000));

      final latin1Doc = latin1.decode(result.bytes, allowInvalid: true);
      expect(latin1Doc, startsWith('%PDF-1.4\n'));
      expect(latin1Doc, contains('xref\n'));
      expect(latin1Doc.trimRight(), endsWith('%%EOF'));
      // TrueType CIDFontType2 + Identity-H + ToUnicode 均已写入
      expect(latin1Doc, contains('/Subtype /Type0'));
      expect(latin1Doc, contains('/Subtype /CIDFontType2'));
      expect(latin1Doc, contains('/Encoding /Identity-H'));
      expect(latin1Doc, contains('/ToUnicode '));
      expect(latin1Doc, contains('/FontFile2 '));
      // A4 横向 MediaBox (841.89 x 595.28)
      expect(latin1Doc, contains('/MediaBox [0 0 841.89 595.28]'));
    });

    test('支持 >6000px 超宽导图多页平铺打印（tiled）与纵向页面方向', () {
      final huge = _buildHugeWideProject();
      final layout = const TreeLayoutEngine().compute(huge);
      expect(layout.bounds.width, greaterThan(6000.0));

      final tiled = MindMapPdfExporter.exportProjectToPdf(
        huge,
        activeSheetLayout: layout,
        options: const PdfExportOptions(
          pageFormat: PdfPageFormat.a4,
          orientation: PdfPageOrientation.portrait,
          paginationMode: PdfPaginationMode.tiled,
          marginPt: 36.0,
          tileScale: 0.5,
          exportAllSheets: false,
        ),
      );

      expect(tiled.sheetCount, 1);
      expect(tiled.pageCount, greaterThan(3));
      final latin1Doc = latin1.decode(tiled.bytes, allowInvalid: true);
      expect(latin1Doc, startsWith('%PDF-1.4\n'));
      // A4 纵向 MediaBox (595.28 x 841.89)
      expect(latin1Doc, contains('/MediaBox [0 0 595.28 841.89]'));
    });
  });

  group('3. 多画布 Markdown 与全部 8 种 NodeKind 往返测试', () {
    test('3 张画布 + 8 种 NodeKind 导出导入无损还原且不打包远程二进制', () {
      final project = _buildRichMultiSheetProject();
      final md = MindMapIoCodec.exportProjectToMarkdown(project);

      // 3 张画布分隔标记
      expect(md, contains('<!-- exmind:sheet '));
      expect(md, contains('title="系统架构"'));
      expect(md, contains('title="研发排期"'));
      expect(md, contains('title="风险清单"'));
      expect(md, contains('\n---\n'));

      // 8 种节点载荷均可读序列化，且绝不包含 thumbnailBase64 二进制
      expect(md, contains('https://example.com/docs?a=1&b=2'));
      expect(md, contains('[清单]'));
      expect(md, contains('```dart'));
      expect(md, contains('[指标] 值=18 | 目标=50 | 单位=ms | 进度=72.0%'));
      expect(md, contains('[!warning]'));
      expect(md, contains('[图片] url=https://example.com/assets/topology.png'));
      expect(md, contains('architecture-spec.pdf'));
      expect(md, isNot(contains('SHOULD_NOT_BE_EMBEDDED_IN_MARKDOWN')));

      // 往返导入还原全部 3 张画布与 8 种节点类型
      final restored = MindMapIoCodec.importProjectFromMarkdown(md);
      final sheets = restored.resolvedSheets;
      expect(sheets.length, 3);
      expect(sheets[0].title, '系统架构');
      expect(sheets[1].title, '研发排期');
      expect(sheets[2].title, '风险清单');

      final s1Kinds = sheets[0].nodes.values.map((n) => n.kind).toSet();
      expect(s1Kinds, containsAll(NodeKind.values));

      final linkNode =
          sheets[0].nodes.values.firstWhere((n) => n.kind == NodeKind.link);
      expect(linkNode.payload?.linkUrl, 'https://example.com/docs?a=1&b=2');

      final checklistNode = sheets[0]
          .nodes
          .values
          .firstWhere((n) => n.kind == NodeKind.checklist);
      expect(checklistNode.payload?.checklistItems.length, 2);
      expect(checklistNode.payload?.checklistItems[0].isDone, true);
      expect(checklistNode.payload?.checklistItems[1].isDone, false);

      final codeNode =
          sheets[0].nodes.values.firstWhere((n) => n.kind == NodeKind.code);
      expect(codeNode.payload?.codeLanguage, 'dart');
      expect(codeNode.payload?.codeContent, contains('Hello & <ExMind>'));

      final metricNode =
          sheets[0].nodes.values.firstWhere((n) => n.kind == NodeKind.metric);
      expect(metricNode.payload?.metricValue, '18');
      expect(metricNode.payload?.metricTarget, '50');
      expect(metricNode.payload?.metricUnit, 'ms');

      final calloutNode =
          sheets[0].nodes.values.firstWhere((n) => n.kind == NodeKind.callout);
      expect(calloutNode.payload?.calloutTone, 'warning');

      final imageNode =
          sheets[0].nodes.values.firstWhere((n) => n.kind == NodeKind.image);
      expect(
        imageNode.payload?.imageWebUrl,
        'https://example.com/assets/topology.png',
      );

      final fileNode =
          sheets[0].nodes.values.firstWhere((n) => n.kind == NodeKind.file);
      expect(fileNode.payload?.fileRef?.name, 'architecture-spec.pdf');
      expect(
        fileNode.payload?.onlineViewUrl,
        'https://example.com/files/architecture-spec.pdf',
      );
      expect(sheets[0].relationships.length, 1);
    });
  });

  group('4. 多画布 .xmind 导出与导入往返测试', () {
    test('exportProjectToXmind 生成标准多画布 ZIP 并完整往返解析全部画布与标注', () {
      final base = _buildRichMultiSheetProject();
      final sheet2 = base.sheets[1];
      final project = base.copyWith(
        activeSheetId: sheet2.id,
        rootNodeId: sheet2.rootNodeId,
        nodes: sheet2.nodes,
        relationships: sheet2.relationships,
        boundaries: sheet2.boundaries,
        summaries: sheet2.summaries,
        inkStrokes: sheet2.inkStrokes,
      );
      final xmindBytes = MindMapIoCodec.exportProjectToXmind(project);

      // 校验 ZIP 结构包含 content.json / manifest.json / metadata.json
      final archive = ZipDecoder().decodeBytes(xmindBytes);
      final names = archive.files.map((f) => f.name).toSet();
      expect(
        names,
        containsAll(<String>[
          'content.json',
          'manifest.json',
          'metadata.json',
        ]),
      );

      final contentJson = jsonDecode(
        utf8.decode(
          archive.files.firstWhere((f) => f.name == 'content.json').content
              as List<int>,
        ),
      ) as List<dynamic>;
      expect(contentJson.length, 3);

      // 往返导入：应加载全部 3 张画布并保持 activeSheetId 指向第二张画布
      final restored = MindMapIoCodec.importProjectFromXmindBytes(
        xmindBytes,
        fallbackName: 'fallback',
      );
      final sheets = restored.resolvedSheets;
      expect(sheets.length, 3);
      expect(sheets.map((s) => s.title).toList(), <String>[
        '系统架构',
        '研发排期',
        '风险清单',
      ]);
      final activeSheet = sheets.firstWhere(
        (s) => s.id == restored.activeSheetId,
      );
      expect(activeSheet.title, '研发排期');

      // 校验首张画布保留自由主题、外框、概要、联系线、任务与备注
      final s1 = sheets[0];
      expect(
        s1.nodes.values.any(
          (n) => n.isFloating && n.title == '自由浮动便签',
        ),
        true,
      );
      expect(s1.boundaries.length, 1);
      expect(s1.boundaries.first.title, '核心模块');
      expect(s1.summaries.length, 1);
      expect(s1.summaries.first.title, '工程指标汇总');
      expect(s1.relationships.length, 1);
      expect(s1.relationships.first.label, '性能约束');
      expect(s1.nodes.values.any((n) => n.isTask && n.isDone), true);
      expect(
        s1.nodes.values.any((n) => n.note.contains('第一行备注')),
        true,
      );
    });
  });

  group('5. ImportExportDialog 入口集成测试', () {
    testWidgets('展示 SVG / PDF / XMind 导出选项且关闭按钮完整可见无越界警告', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      ImportExportAction? picked;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => AetherTheme(
            data: AppTheme.aetherData(brightness: Brightness.light),
            child: child ?? const SizedBox.shrink(),
          ),
          home: Builder(
            builder: (context) {
              return Center(
                child: AetherButton(
                  label: '打开导出中心',
                  onPressed: () async {
                    picked = await showImportExportDialog(
                      context,
                      projectName: '测试项目',
                    );
                  },
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('打开导出中心'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('action_export_svg')), findsOneWidget);
      expect(find.byKey(const Key('action_export_pdf')), findsOneWidget);
      expect(find.byKey(const Key('action_export_xmind')), findsOneWidget);

      await tester.tap(find.byKey(const Key('action_export_pdf')));
      await tester.pumpAndSettle();
      expect(picked, ImportExportAction.exportPdf);

      // 再次打开并测试关闭按钮无越界
      await tester.tap(find.text('打开导出中心'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
    });
  });
}
