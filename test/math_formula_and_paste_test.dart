import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/math_formula_widget.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/rich_clipboard_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/inspector_details_tab.dart';
import 'package:flutter/services.dart';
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

void main() {
  tearDown(() => RichClipboardService.instance.setReaderOverride(null));

  testWidgets('MarkdownNodeContent 渲染行内与块级 LaTeX 公式且忽略 \$50 到 \$100 价格', (tester) async {
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
    );

    const md = r'''
质能方程：$E = mc^2$，预算在 $50 到 $100 之间。

$$
x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}
$$
''';

    final parsed = parseNodeMarkdown(md);
    expect(parsed.where((b) => b.type == MdBlockType.mathBlock).length, 1);
    final inlineMathCount = parsed
        .expand((b) => b.segments)
        .where((s) => s.math)
        .length;
    expect(inlineMathCount, 2); // 1 inline + 1 block

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: MarkdownNodeContent(
                  source: md,
                  baseStyle: const TextStyle(fontSize: 13.5, color: Colors.black),
                  accentColor: const Color(0xFF2563EB),
                  selectable: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MathFormulaWidget), findsNWidgets(2));
    expect(find.textContaining(r'$50'), findsOneWidget);
    expect(find.textContaining(r'$100'), findsOneWidget);
  });

  test('TreeLayoutEngine 准确测量含公式节点且与子节点零重叠', () {
    final root = MindNode(
      id: 'root',
      title: '公式主题\n\$\$\n\\int_{0}^{\\infty} e^{-x^2} dx = \\frac{\\sqrt{\\pi}}{2}\n\$\$',
      childrenIds: const <String>['c1'],
    );
    final child = MindNode(
      id: 'c1',
      title: '行内公式 \$a^2 + b^2 = c^2\$',
    );
    final project = MindMapProject(
      id: 'proj_math',
      name: '公式测试',
      rootNodeId: 'root',
      nodes: <String, MindNode>{'root': root, 'c1': child},
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    final result = const TreeLayoutEngine().compute(project);
    final rRoot = result.nodeRects['root']!;
    final rChild = result.nodeRects['c1']!;
    expect(rRoot.height, greaterThan(80.0));
    expect(rRoot.overlaps(rChild), isFalse);
  });

  testWidgets('节点行内编辑按 Ctrl+V 自动转换 Word HTML + OMML 为 Markdown', (tester) async {
    const wordHtml = '''
<!--StartFragment-->
<p class="MsoNormal">能量：<!--[if gte msEquation 12]><m:oMath><m:r><m:t>E=</m:t></m:r><m:sSup><m:e><m:r><m:t>mc</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup></m:oMath><![endif]--></p>
<!--EndFragment-->
''';
    RichClipboardService.instance.setReaderOverride(
      () async => const RichClipboardPayload(
        html: wordHtml,
        plainText: '能量： E=mc^2',
      ),
    );

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    addTearDown(ctrl.dispose);
    await ctrl.initialize();

    final rootId = ctrl.activeProject!.rootNodeId;
    final viewport = CanvasViewportController();
    addTearDown(viewport.dispose);
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: ListenableBuilder(
                listenable: ctrl,
                builder: (_, _) => MindMapCanvas(
                  controller: ctrl,
                  viewportController: viewport,
                  onEditNote: (_) {},
                  onEditStyle: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    ctrl.startEditing(rootId);
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller!.text, contains(r'$E={mc}^{2}$'));

    ctrl.renameNode(rootId, field.controller!.text);
    ctrl.stopEditing();
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(NodeCard),
        matching: find.byType(MathFormulaWidget),
      ),
      findsOneWidget,
    );
  });

  testWidgets('详情页上下文备注点击 Word 粘贴按钮并切换预览渲染出公式', (tester) async {
    const wordHtml = '''
<!--StartFragment-->
<p class="MsoNormal"><b>勾股定理</b>：<!--[if gte msEquation 12]><m:oMath><m:sSup><m:e><m:r><m:t>a</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup><m:r><m:t>+</m:t></m:r><m:sSup><m:e><m:r><m:t>b</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup><m:r><m:t>=</m:t></m:r><m:sSup><m:e><m:r><m:t>c</m:t></m:r></m:e><m:sup><m:r><m:t>2</m:t></m:r></m:sup></m:sSup></m:oMath><![endif]--></p>
<!--EndFragment-->
''';
    RichClipboardService.instance.setReaderOverride(
      () async => const RichClipboardPayload(
        html: wordHtml,
        plainText: '勾股定理：a^2+b^2=c^2',
      ),
    );

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    addTearDown(ctrl.dispose);
    await ctrl.initialize();

    final root = ctrl.activeProject!.nodes[ctrl.activeProject!.rootNodeId]!;
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: SizedBox(
                width: 360,
                height: 800,
                child: ListenableBuilder(
                  listenable: ctrl,
                  builder: (_, _) => InspectorDetailsTab(
                    controller: ctrl,
                    node: ctrl.activeProject!.nodes[root.id]!,
                    onOpenMcpSettings: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final segFinder = find.byKey(const ValueKey('inspector_note_mode_segmented'));
    await tester.scrollUntilVisible(
      segFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final editSeg = find.descendant(of: segFinder, matching: find.text('编辑'));
    if (editSeg.evaluate().isNotEmpty) {
      await tester.tap(editSeg);
      await tester.pumpAndSettle();
    }

    final pasteBtn = find.byKey(const ValueKey('inspector_note_word_paste_btn'));
    expect(pasteBtn, findsOneWidget);
    await tester.ensureVisible(pasteBtn);
    await tester.tap(pasteBtn);
    await tester.pumpAndSettle();

    final updatedNote = ctrl.activeProject!.nodes[root.id]!.note;
    expect(updatedNote, contains('**勾股定理**'));
    expect(updatedNote, contains(r'$a^{2}+b^{2}=c^{2}$'));

    // 切换至预览模式并确认公式组件已渲染
    await tester.tap(find.descendant(of: segFinder, matching: find.text('预览')));
    await tester.pumpAndSettle();

    expect(find.byType(MathFormulaWidget), findsOneWidget);
  });
}
