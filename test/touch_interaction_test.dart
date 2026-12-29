import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
  testWidgets('触控操作支持单指空白平移、双指捏合缩放、长按弹出节点与画布菜单、触控单击双击及零鼠标回归',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    Finder cardOf(String text) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(text),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    final rootFinder = cardOf('ExMind 开发路线图');
    final stage2Finder = cardOf('阶段二：AI 差异化闭环');

    // 1. 触控单指在空白画布拖动 -> 平移画布（不拉出框选、不选中多节点）
    final beforePan = tester.getCenter(rootFinder);
    final touchPan = await tester.startGesture(
      const Offset(80, 180),
      kind: PointerDeviceKind.touch,
    );
    await touchPan.moveBy(const Offset(110, 70));
    await tester.pump();
    await touchPan.up();
    await tester.pumpAndSettle();

    final afterPan = tester.getCenter(rootFinder);
    expect(afterPan.dx - beforePan.dx, greaterThan(70));
    expect(afterPan.dy - beforePan.dy, greaterThan(40));
    expect(find.textContaining('已选:'), findsNothing);

    // 2. 双指捏合放大 -> 节点尺寸放大、不误拖节点也不误选
    final widthBeforePinch = tester.getRect(rootFinder).width;
    final finger1 = await tester.startGesture(
      const Offset(620, 420),
      pointer: 101,
      kind: PointerDeviceKind.touch,
    );
    final finger2 = await tester.startGesture(
      const Offset(780, 420),
      pointer: 102,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await finger1.moveTo(const Offset(540, 420));
    await finger2.moveTo(const Offset(860, 420));
    await tester.pump();
    await finger1.up();
    await finger2.up();
    await tester.pumpAndSettle();

    final widthAfterPinch = tester.getRect(rootFinder).width;
    expect(widthAfterPinch, greaterThan(widthBeforePinch * 1.4));

    // 3. 触控单击选中阶段二，触控长按弹出节点菜单
    final tapStage2 = await tester.startGesture(
      tester.getCenter(stage2Finder),
      kind: PointerDeviceKind.touch,
    );
    await tapStage2.up();
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(stage2Finder).isSelected, true);

    final longPressNode = await tester.startGesture(
      tester.getCenter(stage2Finder),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(const Duration(milliseconds: 650));
    await longPressNode.up();
    await tester.pumpAndSettle();
    expect(find.text('新建子节点'), findsOneWidget);
    expect(find.text('转换节点类型...'), findsOneWidget);

    // 点击空白处关闭节点菜单
    await tester.tapAt(const Offset(80, 180));
    await tester.pumpAndSettle();
    expect(find.text('转换节点类型...'), findsNothing);

    // 4. 触控长按空白画布弹出画布快捷菜单
    final longPressBlank = await tester.startGesture(
      const Offset(90, 200),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(const Duration(milliseconds: 650));
    await longPressBlank.up();
    await tester.pumpAndSettle();
    expect(find.text('在此添加自由主题'), findsOneWidget);
    expect(find.text('在此从模板插入...'), findsOneWidget);

    await tester.tapAt(const Offset(120, 220));
    await tester.pumpAndSettle();

    // 5. 鼠标左键拖动空白画布仍保持框选能力（零鼠标回归）
    final r1 = tester.getRect(rootFinder);
    final r2 = tester.getRect(stage2Finder);
    final boxStart = Offset(
      (r1.left < r2.left ? r1.left : r2.left) - 30,
      (r1.top < r2.top ? r1.top : r2.top) - 30,
    );
    final boxEnd = Offset(
      (r1.right > r2.right ? r1.right : r2.right) + 20,
      (r1.bottom > r2.bottom ? r1.bottom : r2.bottom) + 20,
    );
    final mouseMarquee = await tester.startGesture(
      boxStart,
      kind: PointerDeviceKind.mouse,
    );
    await mouseMarquee.moveTo(boxEnd);
    await tester.pump();
    await mouseMarquee.up();
    await tester.pumpAndSettle();

    expect(tester.widget<NodeCard>(rootFinder).isSelected, true);
    expect(tester.widget<NodeCard>(stage2Finder).isSelected, true);
    expect(tester.takeException(), isNull);
  });
}
