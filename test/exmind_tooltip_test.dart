import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/exmind_tooltip.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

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
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;

  @override
  Future<NodeChatHistory?> loadNodeChat(String chatKey) async =>
      _chats[chatKey];

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async =>
      _chats[history.nodeId] = history;

  @override
  Future<void> deleteNodeChat(String chatKey) async => _chats.remove(chatKey);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    for (final nodeId in nodeIds) {
      _chats.remove('${projectId}_$nodeId');
    }
  }
}

void main() {
  test('ExMindTooltip.splitShortcut 仅拆分标准快捷键且不误拆 Markdown 或中文说明', () {
    final undo = ExMindTooltip.splitShortcut('撤销 (Ctrl+Z)');
    expect(undo.label, '撤销');
    expect(undo.shortcut, 'Ctrl+Z');

    final sidebar = ExMindTooltip.splitShortcut('收起左侧导航栏 (Ctrl+\\)');
    expect(sidebar.label, '收起左侧导航栏');
    expect(sidebar.shortcut, 'Ctrl+\\');

    final child = ExMindTooltip.splitShortcut('添加子节点 (Tab)');
    expect(child.label, '添加子节点');
    expect(child.shortcut, 'Tab');

    final bold = ExMindTooltip.splitShortcut('加粗 (**文本**)');
    expect(bold.label, '加粗 (**文本**)');
    expect(bold.shortcut, isNull);

    final detach = ExMindTooltip.splitShortcut('断开此连线（转为自由节点）');
    expect(detach.label, '断开此连线（转为自由节点）');
    expect(detach.shortcut, isNull);
  });

  testWidgets('ExMindTooltip 在 AetherOverlayHost 中使用 AetherTooltip 并在组件上方弹出',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AetherTheme(
          data: AetherThemeData(
            seedColor: const Color(0xFF3B6EF5),
            brightness: Brightness.dark,
          ),
          child: AetherOverlayHost(
            child: Scaffold(
              body: Center(
                child: ExMindTooltip(
                  message: '新建子节点 (Tab)',
                  child: const SizedBox(
                    key: ValueKey('hover_target'),
                    width: 48,
                    height: 32,
                    child: Center(child: Text('按钮')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final aetherTooltip =
        tester.widget<AetherTooltip>(find.byType(AetherTooltip));
    expect(aetherTooltip.preferAbove, isTrue);
    expect(aetherTooltip.message, '新建子节点');
    expect(aetherTooltip.shortcut, 'Tab');

    final targetFinder = find.byKey(const ValueKey('hover_target'));
    final targetRect = tester.getRect(targetFinder);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(targetRect.center);
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump(const Duration(milliseconds: 120));

    final tipTextFinder = find.text('新建子节点');
    final keycapFinder = find.text('Tab');
    expect(tipTextFinder, findsOneWidget);
    expect(keycapFinder, findsOneWidget);

    final tipRect = tester.getRect(tipTextFinder);
    expect(
      tipRect.bottom,
      lessThan(targetRect.top),
      reason: 'AetherTooltip 应优先显示在目标组件上方',
    );
  });

  testWidgets('ExMindTooltip 多行文本且无 AetherOverlayHost 时也能直接使用原生 AetherTooltip',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AetherTheme(
          data: AetherThemeData(
            seedColor: const Color(0xFF3B6EF5),
            brightness: Brightness.dark,
          ),
          child: const Scaffold(
            body: Center(
              child: ExMindTooltip(
                message: 'Antigravity · 运行中\n对话：路线图同步\n点击跳转回原现场',
                child: SizedBox(
                  key: ValueKey('multiline_target'),
                  width: 80,
                  height: 24,
                  child: Center(child: Text('多行目标')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final aetherTooltip =
        tester.widget<AetherTooltip>(find.byType(AetherTooltip));
    expect(aetherTooltip.maxLines, isNull);
    expect(aetherTooltip.maxWidth, 360);
    expect(aetherTooltip.preferAbove, isTrue);

    final targetRect = tester.getRect(find.byKey(const ValueKey('multiline_target')));
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(targetRect.center);
    await tester.pump(const Duration(milliseconds: 320));
    await tester.pump(const Duration(milliseconds: 120));

    final tipFinder = find.text('Antigravity · 运行中\n对话：路线图同步\n点击跳转回原现场');
    expect(tipFinder, findsOneWidget);
    expect(tester.getRect(tipFinder).bottom, lessThan(targetRect.top));
  });

  testWidgets('工作台工具栏按钮均采用 AetherTooltip 风格且默认优先上方弹出', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    expect(find.byType(AetherTooltip), findsWidgets);
    final aetherTips =
        tester.widgetList<AetherTooltip>(find.byType(AetherTooltip));
    expect(aetherTips.every((t) => t.preferAbove), isTrue);
  });
}
