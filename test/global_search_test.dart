import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_node.dart';

import 'package:exmind/services/global_search_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/global_search_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

void main() {
  test('跨项目和画布搜索，区分字段、回收站与未保存编辑', () async {
    final storage = InMemoryStorageRepository();
    final controller = MindMapController(
      storage: storage,
      persistAppearance: false,
    );
    await controller.initialize();
    addTearDown(controller.dispose);

    Future<List<GlobalSearchHit>> search(
      String query, [
      GlobalSearchFilter filter = GlobalSearchFilter.all,
      int limit = 120,
    ]) => GlobalSearchService.searchAllProjects(
      controller: controller,
      query: query,
      filter: filter,
      maxResults: limit,
    );

    final first = controller.activeProject!;
    controller.renameNode(first.rootNodeId, 'Orbit 标题');
    final sheet = controller.addSheet(title: '详情');
    final id = controller.activeProject!.rootNodeId;
    controller.updateNodePayload(
      id,
      NodePayload(
        codeContent: 'codeMarker',
        linkUrl: 'https://linkMarker.example',
        linkDescription: 'descriptionMarker',
        fileRef: const AttachmentRef(id: 'doc', name: 'refMarker.pdf'),
        checklistItems: const [
          NodeChecklistItem(id: 'one', text: 'listMarker'),
        ],
      ),
      note: '前文很长' * 12 + '   说明\n  oRBit   结束',
    );
    controller.addNodeAttachment(
      id,
      name: 'photoMarker.jpg',
      localPath: '/pathMarker/a.jpg',
      webFallbackUrl: 'https://urlMarker.example',
    );
    controller.setNodeCustomProp(id, 'keyMarker', 'valueMarker');
    await controller.flushSave();
    await controller.createProject('待删除');
    final trash = controller.activeProject!;
    controller.renameNode(trash.rootNodeId, 'Orbit 已删除');
    await controller.createProject('当前');
    await controller.moveProjectToTrash(trash.id);
    final active = controller.activeProject!;
    controller.toggleTask(active.rootNodeId);
    controller.updateNodePayload(
      active.rootNodeId,
      NodePayload(),
      title: 'Orbit 未保存',
      note: 'Orbit 待办详情',
    );
    expect(
      (await storage.loadProject(active.id))!.nodes[active.rootNodeId]!.title,
      isNot(contains('未保存')),
    );

    final hits = await search('orbit');
    expect(hits.map((h) => h.fieldLabel), ['标题', '标题', '备注']);
    expect(hits.first.isActiveProject, isTrue);
    expect(hits.first.nodeTitle, 'Orbit 未保存');
    expect(hits.last.projectId, first.id);
    expect(hits.last.sheetId, sheet);
    expect(hits.last.snippet, contains('说明 oRBit 结束'));
    for (final hit in hits) {
      expect(
        hit.snippet.substring(hit.matchStart, hit.matchEnd).toLowerCase(),
        'orbit',
      );
    }
    expect(await search('  '), isEmpty);
    expect(await search('orbit', GlobalSearchFilter.all, 1), hasLength(1));
    expect(await search('orbit', GlobalSearchFilter.titles), hasLength(2));
    expect(await search('orbit', GlobalSearchFilter.notes), hasLength(2));
    expect(
      (await search('orbit', GlobalSearchFilter.tasks)).single.isTask,
      isTrue,
    );
    expect(
      (await search('待办详情', GlobalSearchFilter.tasks)).single.fieldLabel,
      '备注',
    );
    expect(await search('orbit', GlobalSearchFilter.files), isEmpty);
    expect(await search('listMarker', GlobalSearchFilter.notes), isEmpty);
    expect(
      (await search('listMarker', GlobalSearchFilter.tasks)).single.fieldLabel,
      '清单',
    );
    for (final entry in {
      'codeMarker': '代码',
      'linkMarker': '链接',
      'descriptionMarker': '链接',
      'keyMarker': '属性',
      'valueMarker': '属性',
      'refMarker': '文件',
      'photoMarker': '文件',
      'pathMarker': '文件',
      'urlMarker': '文件',
    }.entries) {
      final filter = entry.value == '文件'
          ? GlobalSearchFilter.files
          : GlobalSearchFilter.notes;
      expect((await search(entry.key, filter)).single.fieldLabel, entry.value);
      expect((await search(entry.key)).single.nodeId, id);
    }
  });

  testWidgets('窄屏对话框防抖、筛选和方向键确认', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: false,
    );
    await controller.initialize();
    addTearDown(controller.dispose);
    final root = controller.activeProject!.rootNodeId;
    controller.renameNode(root, 'Orbit A');
    final child = controller.addChildNode(root, startEdit: false)!;
    controller.renameNode(child, 'Orbit B');
    await controller.flushSave();
    final theme = AppTheme.aetherData(brightness: Brightness.light);
    GlobalSearchHit? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(theme.toThemeData()),
        builder: (context, child) => AetherTheme(
          data: theme,
          child: AetherOverlayHost(child: child!),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => AetherButton(
              label: '打开',
              onPressed: () async {
                result = await showGlobalSearchDialog(
                  context,
                  controller: controller,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('global_search_dialog')), findsOneWidget);
    final input = find.byKey(const ValueKey('global_search_input'));
    await tester.enterText(
      find.descendant(of: input, matching: find.byType(EditableText)),
      'orbit',
    );
    await tester.pump(const Duration(milliseconds: 159));
    expect(find.text('Orbit A'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    // 项目分组头（根主题同步项目名）+ 去重后的单行标题命中共 2 处。
    expect(find.text('Orbit A'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('global_search_filter_files')));
    await tester.pumpAndSettle();
    expect(find.byType(AetherEmptyState), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('global_search_filter_titles')));
    await tester.pumpAndSettle();
    expect(find.text('Orbit B'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result?.nodeId, child);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: input, matching: find.byType(EditableText)),
      'orbit',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(result, isNull);
  });
}
