import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/dot_grid_painter.dart';
import 'package:exmind/canvas/functional_node_bodies.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/rich_node_body.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/inspector_details_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);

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

final Uint8List _kValidPng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

Widget _wrapApp(Widget child) {
  final theme = AetherThemeData(brightness: Brightness.light);
  return MaterialApp(
    theme: theme.toThemeData(),
    builder: (context, inner) => AetherTheme(
      data: theme,
      child: AetherOverlayHost(child: inner!),
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  group('AetherTouchHitArea semantics', () {
    testWidgets('exposes button, expanded, label, hint, and tap semantics', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var tapped = false;
      await tester.pumpWidget(
        _wrapApp(
          AetherTouchHitArea(
            semanticLabel: '展开分支',
            semanticHint: '双击切换展开状态',
            semanticButton: true,
            semanticExpanded: false,
            onTap: () => tapped = true,
            child: const Text('+3'),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.byType(AetherTouchHitArea)),
        matchesSemantics(
          label: '展开分支',
          hint: '双击切换展开状态',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasExpandedState: true,
          isExpanded: false,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.byType(AetherTouchHitArea));
      await tester.pump();
      expect(tapped, isTrue);
      semantics.dispose();
    });

    testWidgets('exposes checked semantics for checkbox controls', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrapApp(
          AetherTouchHitArea(
            semanticLabel: '任务：发布前回归',
            semanticChecked: true,
            onTap: () {},
            child: const SizedBox(width: 18, height: 18),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.byType(AetherTouchHitArea)),
        matchesSemantics(
          label: '任务：发布前回归',
          hasCheckedState: true,
          isChecked: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    });
  });

  group('NodeCard and _TaskCheckbox semantics', () {
    testWidgets(
      'NodeCard exposes title, kind, depth, parent relationship, selected state, and _TaskCheckbox checked state',
      (tester) async {
        final semantics = tester.ensureSemantics();
        var toggled = false;
        final node = MindNode(
          id: 'child_1',
          parentId: 'root',
          title: '架构评审',
          isTask: true,
          isDone: true,
        );

        await tester.pumpWidget(
          _wrapApp(
            SizedBox(
              width: 240,
              height: 72,
              child: NodeCard(
                node: node,
                depth: 1,
                parentTitle: '中心主题',
                accentColor: Colors.blue,
                canvasStyle: const CanvasStyle(),
                progress: TaskProgress.empty,
                hiddenDescendantCount: 0,
                isSelected: true,
                isEditing: false,
                isDimmed: false,
                isBeingDragged: false,
                onTap: () {},
                onDoubleTap: () {},
                onToggleDone: () => toggled = true,
                onToggleCollapse: () {},
                onCommitEdit: (_) {},
                onCancelEdit: () {},
                onContextAction: (_) {},
                onDragStart: (_) {},
                onDragUpdate: (_) {},
                onDragEnd: () {},
                onDragCancel: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final nodeSem = tester.getSemantics(find.byType(NodeCard));
        expect(nodeSem.label, contains('架构评审'));
        expect(nodeSem.label, contains('普通主题'));
        expect(nodeSem.label, contains('第 1 层'));
        expect(nodeSem.label, contains('父节点：中心主题'));
        expect(nodeSem.flagsCollection.isSelected, Tristate.isTrue);

        final checkboxFinder = find.byType(AetherTouchHitArea).first;
        expect(
          tester.getSemantics(checkboxFinder),
          matchesSemantics(
            label: '任务：架构评审',
            hint: '取消勾选完成',
            hasCheckedState: true,
            isChecked: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
          ),
        );

        await tester.tap(checkboxFinder);
        await tester.pump();
        expect(toggled, isTrue);
        semantics.dispose();
      },
    );
  });

  group('ChecklistNodeBody and MarkdownNodeContent semantics', () {
    testWidgets('ChecklistNodeBody exposes checkbox semantics on each row', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      String? toggledId;
      final node = MindNode(
        id: 'chk_node',
        parentId: 'root',
        title: '上线清单',
        kind: NodeKind.checklist,
        payload: NodePayload(
          checklistItems: const <NodeChecklistItem>[
            NodeChecklistItem(id: 'i1', text: '通过单元测试', isDone: true),
            NodeChecklistItem(id: 'i2', text: '更新发布说明', isDone: false),
          ],
        ),
      );

      await tester.pumpWidget(
        _wrapApp(
          SizedBox(
            width: 260,
            height: 180,
            child: ChecklistNodeBody(
              node: node,
              accentColor: Colors.blue,
              textColor: Colors.black,
              isInverted: false,
              onToggleContentCollapsed: () {},
              onToggleItem: (id) => toggledId = id,
              onEditContent: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.bySemanticsLabel('通过单元测试')),
        matchesSemantics(
          label: '通过单元测试',
          hasCheckedState: true,
          isChecked: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('更新发布说明')),
        matchesSemantics(
          label: '更新发布说明',
          hasCheckedState: true,
          isChecked: false,
          hasTapAction: true,
        ),
      );

      await tester.tap(find.byKey(const ValueKey('chk_chk_node_i2')));
      await tester.pump();
      expect(toggledId, 'i2');
      semantics.dispose();
    });

    testWidgets('MarkdownNodeContent exposes SemanticsFlag.isHeader for headings', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrapApp(
          const SizedBox(
            width: 280,
            child: MarkdownNodeContent(
              source: '# 架构总览\n\n这是正文段落',
              baseStyle: TextStyle(fontSize: 13, color: Colors.black),
              accentColor: Colors.blue,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final headingSem = tester.getSemantics(find.bySemanticsLabel('架构总览'));
      expect(headingSem.flagsCollection.isHeader, isTrue);

      final paraSem = tester.getSemantics(find.bySemanticsLabel('这是正文段落'));
      expect(paraSem.flagsCollection.isHeader, isFalse);
      semantics.dispose();
    });
  });

  group('Branch collapse badge and ExcludeSemantics on decorative layers', () {
    testWidgets(
      'MindMapCanvas branch collapse badge exposes button + expanded state and minimap/grid are excluded',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.binding.setSurfaceSize(const Size(1200, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _MemStorage();
        final controller = MindMapController(
          storage: storage,
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await controller.initialize();
        addTearDown(controller.dispose);

        final project = controller.activeProject!;
        final rootId = project.rootNodeId;
        final branchId = project.nodes[rootId]!.childrenIds.firstWhere(
          (id) => project.nodes[id]?.hasChildren == true,
          orElse: () {
            final childId = controller.addChildNode(rootId, startEdit: false)!;
            controller.addChildNode(childId, startEdit: false);
            return childId;
          },
        );
        final branchTitle = controller.activeProject!.nodes[branchId]!.title;
        final viewportController = CanvasViewportController();

        await tester.pumpWidget(
          _wrapApp(
            SizedBox(
              width: 1200,
              height: 800,
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => MindMapCanvas(
                  controller: controller,
                  viewportController: viewportController,
                  showMinimap: true,
                  onEditNote: (_) {},
                  onEditStyle: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        final collapseBtnFinder = find.descendant(
          of: find.byKey(ValueKey('collapse_btn_$branchId')),
          matching: find.byType(AetherTouchHitArea),
        );
        expect(collapseBtnFinder, findsOneWidget);

        // Expanded state on branch collapse badge
        expect(
          tester.getSemantics(collapseBtnFinder),
          matchesSemantics(
            label: '折叠分支「$branchTitle」',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasExpandedState: true,
            isExpanded: true,
            hasTapAction: true,
          ),
        );

        // Toggle collapse and verify collapsed state
        controller.toggleCollapse(branchId);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        final hiddenCount = controller.countDescendants(branchId);
        expect(
          tester.getSemantics(collapseBtnFinder),
          matchesSemantics(
            label: '展开分支「$branchTitle」（隐藏 $hiddenCount 个子节点）',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasExpandedState: true,
            isExpanded: false,
            hasTapAction: true,
          ),
        );

        // Verify dot grid layer is wrapped in ExcludeSemantics
        final dotGridFinder = find.byType(CanvasDotGridLayer);
        expect(dotGridFinder, findsOneWidget);
        expect(
          find.descendant(
            of: dotGridFinder,
            matching: find.byType(ExcludeSemantics),
          ),
          findsOneWidget,
        );

        // Verify decorative edge painter is wrapped in ExcludeSemantics
        final edgeLayerExclude = find.ancestor(
          of: find.byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                w.painter.runtimeType.toString() == 'MindMapEdgePainter',
          ),
          matching: find.byType(ExcludeSemantics),
        );
        expect(edgeLayerExclude, findsWidgets);

        // Verify minimap is wrapped in ExcludeSemantics
        final minimapExclude = find.ancestor(
          of: find.byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                w.painter.runtimeType.toString() == '_MinimapPainter',
          ),
          matching: find.byType(ExcludeSemantics),
        );
        expect(minimapExclude, findsWidgets);

        semantics.dispose();
      },
    );
  });

  group('NodePayload.imageAltText, inspector input, and Image semanticLabel', () {
    test('NodePayload serializes imageAltText with backward compatibility', () {
      final legacy = NodePayload.fromJson(<String, dynamic>{
        'imageWebUrl': 'https://example.com/diagram.png',
      });
      expect(legacy.imageAltText, isNull);
      expect(legacy.toJson().containsKey('imageAltText'), isFalse);

      final withAlt = legacy.copyWith(imageAltText: '系统架构流程图');
      final json = withAlt.toJson();
      expect(json['imageAltText'], '系统架构流程图');

      final roundTripped = NodePayload.fromJson(json);
      expect(roundTripped.imageAltText, '系统架构流程图');
      expect(roundTripped, equals(withAlt));

      final cleared = withAlt.copyWith(imageAltText: null);
      expect(cleared.imageAltText, isNull);
      expect(cleared.toJson().containsKey('imageAltText'), isFalse);
    });

    test(
      'resolveMediaSemanticLabel prefers alt text and falls back descriptively',
      () {
        final withAlt = MindNode(
          id: 'img1',
          parentId: 'root',
          title: '节点标题',
          kind: NodeKind.image,
          payload: NodePayload(imageAltText: '自定义替代文本'),
        );
        expect(resolveMediaSemanticLabel(withAlt), '自定义替代文本');

        final titleFallback = MindNode(
          id: 'img2',
          parentId: 'root',
          title: '产品原型图',
          kind: NodeKind.image,
          payload: NodePayload(),
        );
        expect(resolveMediaSemanticLabel(titleFallback), '产品原型图');

        final pathFallback = MindNode(
          id: 'img3',
          parentId: 'root',
          title: '',
          kind: NodeKind.image,
          payload: NodePayload(imageLocalPath: '/tmp/architecture_v2.png'),
        );
        expect(resolveMediaSemanticLabel(pathFallback), 'architecture_v2.png');

        final fileNode = MindNode(
          id: 'file1',
          parentId: 'root',
          title: '方案',
          kind: NodeKind.file,
          payload: NodePayload(
            fileRef: const AttachmentRef(id: 'a1', name: '设计方案.pdf'),
          ),
        );
        expect(
          resolveMediaSemanticLabel(fileNode, pageIndex: 2),
          '设计方案.pdf 第 2 页预览',
        );
      },
    );

    testWidgets('ImageNodeBody passes semanticLabel to Image widget', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final thumbB64 = base64Encode(_kValidPng1x1);
      final imgNode = MindNode(
        id: 'img_sem',
        parentId: 'root',
        title: '网络拓扑图',
        kind: NodeKind.image,
        payload: NodePayload(
          imageAltText: '核心微服务通信拓扑图',
          thumbnailBase64: thumbB64,
          thumbnailMime: 'image/png',
          thumbnailWidth: 1,
          thumbnailHeight: 1,
        ),
      );

      await tester.pumpWidget(
        _wrapApp(
          SizedBox(
            width: 248,
            height: 180,
            child: ImageNodeBody(
              node: imgNode,
              accentColor: Colors.blue,
              textColor: Colors.black,
              isInverted: false,
              onToggleContentCollapsed: () {},
              onOpenLightbox: () {},
              onRelocateMedia: () {},
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final img = tester.widget<Image>(find.byType(Image).first);
        await precacheImage(
          img.image,
          tester.element(find.byType(ImageNodeBody)),
        );
      });
      await tester.pump();

      final imageFinder = find.byType(Image).first;
      final imageWidget = tester.widget<Image>(imageFinder);
      expect(imageWidget.semanticLabel, '核心微服务通信拓扑图');

      final imageSem = tester.getSemantics(find.bySemanticsLabel('核心微服务通信拓扑图'));
      expect(imageSem.label, '核心微服务通信拓扑图');
      expect(imageSem.flagsCollection.isImage, isTrue);
      semantics.dispose();
    });

    testWidgets(
      'InspectorDetailsTab exposes imageAltText input for image nodes',
      (tester) async {
        final storage = _MemStorage();
        final controller = MindMapController(
          storage: storage,
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await controller.initialize();
        addTearDown(controller.dispose);

        final rootId = controller.activeProject!.rootNodeId;
        final imgId = controller.addRichNode(
          parentId: rootId,
          title: '架构图',
          kind: NodeKind.image,
          payload: NodePayload(imageWebUrl: 'https://example.com/arch.png'),
        );
        expect(imgId, isNotNull);
        final imgNode = controller.activeProject!.nodes[imgId!]!;

        await tester.pumpWidget(
          _wrapApp(
            SizedBox(
              width: 320,
              height: 640,
              child: InspectorDetailsTab(
                controller: controller,
                node: imgNode,
                onOpenMcpSettings: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final altField = find.byKey(const ValueKey('image_alt_text_input'));
        expect(altField, findsOneWidget);

        await tester.enterText(altField, '展示三层服务架构的示意图');
        await tester.pump();

        final updatedNode = controller.activeProject!.nodes[imgId]!;
        expect(updatedNode.payload?.imageAltText, '展示三层服务架构的示意图');
      },
    );
  });
}
