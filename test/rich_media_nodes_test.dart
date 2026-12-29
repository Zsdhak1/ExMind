import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/rich_node_body.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/media_preview_service.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_finders.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);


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
      projects[projectId];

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
      projects[project.id] = project;
}

/// 最小合法 1x1 透明 PNG（用于图片头探测与真实磁盘渲染测试）。
final Uint8List _kValidPng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// 构造最小合法 `.pptx` ZIP 字节流（含 2 页幻灯片 XML + 封面缩略图）。
Uint8List _buildMinimalPptxBytes() {
  final archive = Archive();
  archive.addFile(
    ArchiveFile('docProps/thumbnail.jpeg', _kValidPng1x1.length, _kValidPng1x1),
  );
  const slide1Xml = '''
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
       xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree><p:sp><p:txBody>
    <a:p><a:r><a:t>ExMind 架构演进汇报</a:t></a:r></a:p>
    <a:p><a:r><a:t>第一页要点：单节点多模态能力</a:t></a:r></a:p>
  </p:txBody></p:sp></p:spTree></p:cSld>
</p:sld>''';
  const slide2Xml = '''
<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"
       xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
  <p:cSld><p:spTree><p:sp><p:txBody>
    <a:p><a:r><a:t>性能与缓存架构</a:t></a:r></a:p>
    <a:p><a:r><a:t>收起态跳过重媒体解码</a:t></a:r></a:p>
  </p:txBody></p:sp></p:spTree></p:cSld>
</p:sld>''';
  final s1 = utf8.encode(slide1Xml);
  final s2 = utf8.encode(slide2Xml);
  archive.addFile(ArchiveFile('ppt/slides/slide1.xml', s1.length, s1));
  archive.addFile(ArchiveFile('ppt/slides/slide2.xml', s2.length, s2));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('阶段 B：节点扩展模型、图片头探测、PPTX 兜底解析与排版零重叠', () {
    test('MindNode JSON 向后兼容旧数据并完整往返 image / file / isContentCollapsed', () {
      // 1. 旧版 JSON 无 kind / payload / isContentCollapsed 字段
      final legacy = MindNode.fromJson(<String, dynamic>{
        'id': 'legacy_1',
        'parentId': 'root',
        'title': '旧版普通节点',
      });
      expect(legacy.kind, NodeKind.topic);
      expect(legacy.payload, isNull);
      expect(legacy.isContentCollapsed, false);
      expect(legacy.toJson().containsKey('kind'), false);
      expect(legacy.toJson().containsKey('isContentCollapsed'), false);

      // 2. 文件节点完整往返
      final fileNode = MindNode(
        id: 'file_1',
        parentId: 'root',
        title: '产品方案.pptx',
        kind: NodeKind.file,
        isContentCollapsed: true,
        payload: NodePayload(
          fileRef: const AttachmentRef(
            id: 'att_1',
            name: '产品方案.pptx',
            localPath: r'C:\docs\产品方案.pptx',
            mimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          ),
          fileDisplayMode: FileNodeDisplayMode.inlinePreview,
          previewPage: 3,
          pageCount: 12,
          fileSizeBytes: 2048000,
          previewAspectRatio: 1.5,
          displayWidth: 320,
        ),
      );
      final restored = MindNode.fromJson(fileNode.toJson());
      expect(restored.kind, NodeKind.file);
      expect(restored.isContentCollapsed, true);
      expect(restored.payload?.fileDisplayMode, FileNodeDisplayMode.inlinePreview);
      expect(restored.payload?.previewPage, 3);
      expect(restored.payload?.pageCount, 12);
      expect(restored.payload?.fileRef?.name, '产品方案.pptx');
      expect(restored.payload?.displayWidth, 320);
    });

    test('纯 Dart 图片头尺寸秒探、PPTX 轻量翻页解析、LRU 缓存与并发限流均工作正常', () async {
      // PNG 头部尺寸精确探测
      final pngDims = probeImageHeaderBytes(_kValidPng1x1);
      expect(pngDims, isNotNull);
      expect(pngDims!.width, 1.0);
      expect(pngDims.height, 1.0);

      // PPTX 纯 Dart 解析：页 1 含缩略图与标题，页 2 正确翻页
      final pptxBytes = _buildMinimalPptxBytes();
      final p1 = parsePptxBytesFallback(pptxBytes, page: 1);
      expect(p1.status, FilePreviewStatus.readySlideOutline);
      expect(p1.pageIndex, 1);
      expect(p1.pageCount, 2);
      expect(p1.slideTitle, 'ExMind 架构演进汇报');
      expect(p1.slideBullets, contains('第一页要点：单节点多模态能力'));
      expect(p1.imageBytes, isNotNull);

      final p2 = parsePptxBytesFallback(pptxBytes, page: 2);
      expect(p2.pageIndex, 2);
      expect(p2.slideTitle, '性能与缓存架构');
      expect(p2.slideBullets, contains('收起态跳过重媒体解码'));

      // 有界 LRU 缓存淘汰旧项
      final cache = BoundedLruCache<String, int>(maxEntries: 2);
      cache.put('a', 1);
      cache.put('b', 2);
      expect(cache.get('a'), 1); // 刷新 a
      cache.put('c', 3); // 淘汰 b
      expect(cache.get('b'), isNull);
      expect(cache.get('a'), 1);
      expect(cache.get('c'), 3);

      // 并发池严格限制同时运行数 <= 2
      final pool = AsyncPermitPool(2);
      var active = 0;
      var maxSeen = 0;
      await Future.wait(
        List.generate(
          6,
          (_) => pool.run(() async {
            active++;
            if (active > maxSeen) maxSeen = active;
            await Future<void>.delayed(const Duration(milliseconds: 15));
            active--;
          }),
        ),
      );
      expect(maxSeen, lessThanOrEqualTo(2));
    });

    test('TreeLayoutEngine 混排图片节点、双形态文件节点与收起收纳态零重叠且高度收缩准确', () {
      const engine = TreeLayoutEngine();
      final imgExpanded = MindNode(
        id: 'img_1',
        parentId: 'root',
        title: '架构图.png',
        kind: NodeKind.image,
        payload: NodePayload(
          imageNaturalWidth: 1600,
          imageNaturalHeight: 900,
          displayWidth: 260,
        ),
      );
      final imgCollapsed = imgExpanded.copyWith(
        id: 'img_2',
        isContentCollapsed: true,
      );
      final filePreview = MindNode(
        id: 'file_1',
        parentId: 'root',
        title: '需求规格.pdf',
        kind: NodeKind.file,
        payload: NodePayload(
          fileRef: const AttachmentRef(id: 'f1', name: '需求规格.pdf'),
          fileDisplayMode: FileNodeDisplayMode.inlinePreview,
          previewAspectRatio: 0.78,
          displayWidth: 280,
        ),
      );
      final fileBadge = filePreview.copyWith(
        id: 'file_2',
        payload: filePreview.payload!.copyWith(
          fileDisplayMode: FileNodeDisplayMode.badgeCard,
        ),
      );
      final project = MindMapProject(
        id: 'p_rich',
        name: '富节点排版测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '中心主题',
            childrenIds: const ['img_1', 'img_2', 'file_1', 'file_2'],
          ),
          'img_1': imgExpanded,
          'img_2': imgCollapsed,
          'file_1': filePreview,
          'file_2': fileBadge,
        },
      );

      final layout = engine.compute(project);
      final rImgExp = layout.nodeRects['img_1']!;
      final rImgCol = layout.nodeRects['img_2']!;
      final rFilePrev = layout.nodeRects['file_1']!;
      final rFileBadge = layout.nodeRects['file_2']!;

      // 展开态显著高于收起态与卡片态
      expect(rImgExp.height, greaterThan(rImgCol.height + 60));
      expect(rFilePrev.height, greaterThan(rFileBadge.height + 100));

      // 所有节点两两零重叠
      final rects = layout.nodeRects.values.toList();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(rects[i].overlaps(rects[j]), false);
        }
      }
    });
  });

  testWidgets('画布真实渲染图片节点与文件双形态节点，支持收起收纳、Alt+P 切换预览与居中灯箱',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tempDir = Directory.systemTemp.createTempSync('exmind_rich_test_');
    addTearDown(() {
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    });

    final imgFile = File('${tempDir.path}${Platform.pathSeparator}demo.png');
    imgFile.writeAsBytesSync(_kValidPng1x1);
    final mdFile = File('${tempDir.path}${Platform.pathSeparator}spec.md');
    mdFile.writeAsStringSync('# ExMind 预览测试\n- 支持双形态切换\n- 支持异步预览');
    final mdSize = mdFile.lengthSync();

    final storage = _MemStorage();
    final proj = MindMapProject(
      id: 'proj_rich_ui',
      name: '富节点交互测试',
      rootNodeId: 'root',
      nodes: <String, MindNode>{
        'root': MindNode(
          id: 'root',
          title: '富节点交互测试',
          childrenIds: const ['img_node', 'file_node'],
        ),
        'img_node': MindNode(
          id: 'img_node',
          parentId: 'root',
          title: '界面截图.png',
          kind: NodeKind.image,
          payload: NodePayload(
            imageLocalPath: imgFile.path,
            imageNaturalWidth: 800,
            imageNaturalHeight: 500,
            displayWidth: 248,
          ),
        ),
        'file_node': MindNode(
          id: 'file_node',
          parentId: 'root',
          title: 'spec.md',
          kind: NodeKind.file,
          payload: NodePayload(
            fileRef: AttachmentRef(
              id: 'att_md',
              name: 'spec.md',
              localPath: mdFile.path,
              mimeType: 'text/markdown',
            ),
            fileDisplayMode: FileNodeDisplayMode.badgeCard,
            fileSizeBytes: mdSize,
          ),
        ),
      },
    );
    await storage.saveProject(proj);
    await storage.saveIndex(
      ProjectIndex(
        lastActiveProjectId: proj.id,
        projects: <ProjectSummary>[
          ProjectSummary(
            id: proj.id,
            name: proj.name,
            updatedAt: proj.updatedAt,
            nodeCount: proj.nodes.length,
          ),
        ],
      ),
    );

    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pumpAndSettle();

    Finder cardOf(String title) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(title),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    // 1. 图片节点默认展开；点击收起收纳按钮后高度显著收缩，Ctrl+Z 一步恢复展开
    final imgExpandedHeight = tester.getRect(cardOf('界面截图.png')).height;
    await tester.tap(find.byKey(const ValueKey('toggle_content_collapse_img_node')));
    await tester.pumpAndSettle();
    final imgCollapsedHeight = tester.getRect(cardOf('界面截图.png')).height;
    expect(imgCollapsedHeight, lessThan(imgExpandedHeight - 50));

    await tester.tap(findExMindTooltip('撤销 (Ctrl+Z)'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(cardOf('界面截图.png')).height,
      closeTo(imgExpandedHeight, 1.0),
    );

    // 2. 文件节点初始为「文件类型 + 文件名」卡片态，点击形态切换按钮进入「直接内容预览」态并展示真实文件内容
    final fileBadgeHeight = tester.getRect(cardOf('spec.md')).height;
    await tester.runAsync(() async {
      await MediaPreviewService.instance.loadFilePreview(
        localPath: mdFile.path,
        fileName: 'spec.md',
        mimeType: 'text/markdown',
        page: 1,
        targetWidth: 448,
      );
    });
    await tester.tap(find.byKey(const ValueKey('toggle_file_mode_file_node')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final filePreviewHeight = tester.getRect(cardOf('spec.md')).height;
    expect(filePreviewHeight, greaterThan(fileBadgeHeight + 80));
    expect(find.textContaining('支持双形态切换'), findsOneWidget);

    // 3. 选中文件节点后按 Alt+E 一键收起收纳，再按 Alt+E 展开
    await tester.tap(cardOf('spec.md'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(tester.getRect(cardOf('spec.md')).height, lessThan(fileBadgeHeight));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(cardOf('spec.md')).height, closeTo(filePreviewHeight, 1.0));

    // 4. 点击放大查看打开居中灯箱（画布保留在底层不被切走），按 Esc 干净关闭
    await tester.tap(
      find.descendant(
        of: cardOf('界面截图.png'),
        matching: findExMindTooltip('放大查看'),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MediaLightboxSheet), findsOneWidget);
    expect(find.byType(MindMapCanvas), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MediaLightboxSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
