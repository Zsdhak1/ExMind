import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/theme/node_palette.dart';
import 'package:exmind/ui/color_picker_popover.dart';
import 'package:exmind/ui/inspector_style_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

Widget _wrapAether(Widget child) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.dark,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, inner) => AetherTheme(
      data: aether,
      child: AetherOverlayHost(child: inner!),
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topRight,
        child: SizedBox(width: 340, height: 800, child: child),
      ),
    ),
  );
}

Future<MindMapController> _createController() async {
  final now = DateTime(2026, 12, 26).toUtc();
  final project = MindMapProject(
    id: 'proj_color_test',
    name: '选色测试',
    rootNodeId: 'root',
    nodes: {
      'root': MindNode(
        id: 'root',
        parentId: null,
        title: '中心主题',
        childrenIds: const ['child'],
        createdAt: now,
        updatedAt: now,
      ),
      'child': MindNode(
        id: 'child',
        parentId: 'root',
        title: '测试节点',
        createdAt: now,
        updatedAt: now,
      ),
    },
    createdAt: now,
    updatedAt: now,
  );
  final storage = _MemStorage()..projects[project.id] = project;
  await storage.saveIndex(
    ProjectIndex(
      projects: [
        ProjectSummary(
          id: project.id,
          name: project.name,
          nodeCount: project.nodes.length,
          updatedAt: now,
        ),
      ],
      lastActiveProjectId: project.id,
    ),
  );
  final ctrl = MindMapController(
    storage: storage,
    persistAppearance: false,
    enableLocalBridge: false,
  );
  await ctrl.initialize();
  ctrl.selectNode('child');
  return ctrl;
}

Finder _swatchFinder(String hex) => find.descendant(
      of: find.byType(AetherColorPicker),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.button == true &&
            w.properties.label == hex,
      ),
    );

void main() {
  test('buildCanvasColorSwatches 固定预设色始终靠前且不移位，自定义最近用色追加在末尾', () {
    const cs = CanvasStyle();
    final scheme = NodePalette.schemeById(cs.colorSchemeId);
    final customRecents = <String>[
      '#112233',
      '#445566',
      '#778899',
      '#223344',
      '#556677',
      '#8899AA',
      '#AABBCC',
    ];
    final swatches = buildCanvasColorSwatches(
      cs,
      recentHexes: [
        colorToHexString(kCanvasStandardSwatches.first),
        ...customRecents,
      ],
    );
    final hexes = swatches.map(colorToHexString).toList();
    final expectedFixedCount = {
      ...scheme.previewSwatches.map(colorToHexString),
      ...kCanvasStandardSwatches.map(colorToHexString),
    }.length;

    // 前 expectedFixedCount 项全部为固定预设色，且首部严格等于方案预览色
    for (var i = 0; i < scheme.previewSwatches.length; i++) {
      expect(hexes[i], colorToHexString(scheme.previewSwatches[i]));
    }
    for (final c in kCanvasStandardSwatches) {
      final idx = hexes.indexOf(colorToHexString(c));
      expect(idx, greaterThanOrEqualTo(0));
      expect(idx, lessThan(expectedFixedCount));
    }
    // 尾部最多追加 6 个非预设自定义最近用色
    final tail = hexes.sublist(expectedFixedCount);
    expect(tail, customRecents.take(6).toList());
  });

  testWidgets('点击底部预设颜色精确选中目标色，不覆盖为相邻色且同色不重复入撤销栈', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = await _createController();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrapAether(
        ListenableBuilder(
          listenable: ctrl,
          builder: (_, _) => InspectorStyleTab(
            controller: ctrl,
            node: ctrl.selectedNode!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 打开填充颜色 Popover（第 1 个 AetherColorWell）
    await tester.tap(find.byType(AetherColorWell).first);
    await tester.pumpAndSettle();

    final initialSwatches = tester
        .widget<AetherColorPicker>(find.byType(AetherColorPicker))
        .swatches
        .map(colorToHexString)
        .toList();

    for (final targetHex in const ['#4F46E5', '#EA580C', '#DC2626']) {
      final target = _swatchFinder(targetHex);
      expect(target, findsOneWidget, reason: 'swatch $targetHex exists');
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();

      expect(ctrl.selectedNode!.style.fillColorHex, targetHex);
      final afterSwatches = tester
          .widget<AetherColorPicker>(find.byType(AetherColorPicker))
          .swatches
          .map(colorToHexString)
          .toList();
      expect(afterSwatches, initialSwatches);
    }

    // 连续点击同一预设色不产生重复撤销步骤
    await tester.tap(_swatchFinder('#DC2626'));
    await tester.pumpAndSettle();
    expect(ctrl.selectedNode!.style.fillColorHex, '#DC2626');
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.selectedNode!.style.fillColorHex, '#EA580C');

    // 等待防抖计时器完成，确保无残留 Timer
    await tester.pump(const Duration(milliseconds: 650));
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击尾部最后一个自定义最近用色精确选中目标色，防抖后更新最近记录且卸载无异常',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = await _createController();
    addTearDown(ctrl.dispose);

    ctrl.recordRecentColor('#112233');
    ctrl.recordRecentColor('#445566');
    ctrl.recordRecentColor('#778899');

    await tester.pumpWidget(
      _wrapAether(
        ListenableBuilder(
          listenable: ctrl,
          builder: (_, _) => InspectorStyleTab(
            controller: ctrl,
            node: ctrl.selectedNode!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AetherColorWell).first);
    await tester.pumpAndSettle();

    // 列表中最后一个自定义色为 #112233（因 recentColors 头插顺序为 #778899, #445566, #112233）
    final lastCustom = _swatchFinder('#112233');
    expect(lastCustom, findsOneWidget);
    await tester.ensureVisible(lastCustom);
    await tester.pumpAndSettle();
    await tester.tap(lastCustom);
    await tester.pumpAndSettle();

    expect(ctrl.selectedNode!.style.fillColorHex, '#112233');

    // 等待 650ms 防抖提交，验证最近用色更新为 #112233
    await tester.pump(const Duration(milliseconds: 650));
    expect(ctrl.recentColors.first, '#112233');

    // 再次点击另一颜色后立刻卸载组件，验证 scheduleMicrotask 不会抛异常
    await tester.tap(_swatchFinder('#445566'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('选色后 600ms 内点清除不会记录最近用色，弹窗停留超 600ms 色板不跳动，且多选同色正常应用',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = await _createController();
    addTearDown(ctrl.dispose);

    // 1. 选色后 600ms 内点「恢复默认」，不得将该色记入 recentColors
    await tester.pumpWidget(
      _wrapAether(
        ListenableBuilder(
          listenable: ctrl,
          builder: (_, _) => InspectorStyleTab(
            controller: ctrl,
            node: ctrl.selectedNode!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AetherColorWell).first);
    await tester.pumpAndSettle();
    await tester.tap(_swatchFinder('#4F46E5'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 650));
    expect(ctrl.selectedNode!.style.fillColorHex, isNull);
    expect(ctrl.recentColors, isNot(contains('#4F46E5')));

    // 2. 弹窗保持打开超过 600ms，底部自定义色板不得跳动重排
    ctrl.recordRecentColor('#223344');
    ctrl.recordRecentColor('#556677');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AetherColorWell).first);
    await tester.pumpAndSettle();
    final beforeOrder = tester
        .widget<AetherColorPicker>(find.byType(AetherColorPicker))
        .swatches
        .map(colorToHexString)
        .toList();
    await tester.tap(_swatchFinder('#223344'));
    await tester.pump(const Duration(milliseconds: 800));
    expect(ctrl.recentColors.first, '#223344');
    final afterOrder = tester
        .widget<AetherColorPicker>(find.byType(AetherColorPicker))
        .swatches
        .map(colorToHexString)
        .toList();
    expect(afterOrder, beforeOrder);

    // 3. 多选同色：节点 A 已为 #223344，节点 B 无色；点击 #223344 应成功应用到节点 B
    final siblingId = ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false)!;
    ctrl.setSelectedNodes(<String>{'child', siblingId});
    await tester.pumpAndSettle();
    await tester.tap(_swatchFinder('#223344'));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[siblingId]!.style.fillColorHex, '#223344');
    await tester.pump(const Duration(milliseconds: 650));
    expect(tester.takeException(), isNull);
  });
}
