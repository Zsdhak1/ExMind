import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/exmind_tooltip.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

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

  testWidgets('ExMindTooltip 在 AetherOverlayHost 中使用 AetherTooltip 并在组件上方弹出', (
    tester,
  ) async {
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

    final aetherTooltip = tester.widget<AetherTooltip>(
      find.byType(AetherTooltip),
    );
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

  testWidgets(
    'ExMindTooltip 多行文本且无 AetherOverlayHost 时也能直接使用原生 AetherTooltip',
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

      final aetherTooltip = tester.widget<AetherTooltip>(
        find.byType(AetherTooltip),
      );
      expect(aetherTooltip.maxLines, isNull);
      expect(aetherTooltip.maxWidth, 360);
      expect(aetherTooltip.preferAbove, isTrue);

      final targetRect = tester.getRect(
        find.byKey(const ValueKey('multiline_target')),
      );
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(targetRect.center);
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump(const Duration(milliseconds: 120));

      final tipFinder = find.text('Antigravity · 运行中\n对话：路线图同步\n点击跳转回原现场');
      expect(tipFinder, findsOneWidget);
      expect(tester.getRect(tipFinder).bottom, lessThan(targetRect.top));
    },
  );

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
    final aetherTips = tester.widgetList<AetherTooltip>(
      find.byType(AetherTooltip),
    );
    expect(aetherTips.every((t) => t.preferAbove), isTrue);
  });

  group('ExMindTooltip WCAG 2.2 SC 1.4.13', () {
    testWidgets('悬停与键盘聚焦时默认持续显示超过 5 秒', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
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
                    message: '撤销 (Ctrl+Z)',
                    child: AetherButton(
                      focusNode: focus,
                      label: '撤销按钮',
                      onPressed: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      // 悬停持续超过 5 秒
      await mouse.moveTo(tester.getCenter(find.text('撤销按钮')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('撤销'), findsOneWidget);
      expect(find.text('Ctrl+Z'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('撤销'), findsOneWidget);

      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(find.text('撤销'), findsNothing);

      // 键盘聚焦持续超过 5 秒
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      focus.requestFocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('撤销'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('撤销'), findsOneWidget);
    });

    testWidgets('指针从触发器移到提示卡片上保持可见，移出后宽限结束关闭', (tester) async {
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
                    message: '多行详情第一行\n多行详情第二行',
                    child: const SizedBox(
                      key: ValueKey('hover_bridge_target'),
                      width: 80,
                      height: 32,
                      child: Center(child: Text('触发器')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      final targetRect = tester.getRect(
        find.byKey(const ValueKey('hover_bridge_target')),
      );
      await mouse.moveTo(targetRect.center);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final tipFinder = find.text('多行详情第一行\n多行详情第二行');
      expect(tipFinder, findsOneWidget);

      // 跨越触发器与提示卡片之间的间隙
      final tipRect = tester.getRect(tipFinder);
      await mouse.moveTo(
        Offset(targetRect.center.dx, (targetRect.top + tipRect.bottom) / 2),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(tipFinder, findsOneWidget);

      // 移入提示卡片内部并停留超过 5 秒
      await mouse.moveTo(tipRect.center);
      await tester.pump(const Duration(seconds: 6));
      expect(tipFinder, findsOneWidget);

      // 移出后在 120ms 宽限内仍可见，宽限结束后关闭
      await mouse.moveTo(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tipFinder, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();
      expect(tipFinder, findsNothing);
    });

    testWidgets('按 Escape 可关闭悬停（无 AetherOverlayHost）与聚焦提示且不移动焦点', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(
              seedColor: const Color(0xFF3B6EF5),
              brightness: Brightness.dark,
            ),
            child: Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 24,
                  children: [
                    const ExMindTooltip(
                      message: '独立路由悬停提示',
                      child: SizedBox(
                        width: 96,
                        height: 32,
                        child: Center(child: Text('悬停目标')),
                      ),
                    ),
                    ExMindTooltip(
                      message: '键盘聚焦提示',
                      child: AetherButton(
                        focusNode: focus,
                        label: '聚焦按钮',
                        onPressed: () {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      // 1) 悬停打开（无 AetherOverlayHost），按 Escape 关闭
      await mouse.moveTo(tester.getCenter(find.text('悬停目标')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('独立路由悬停提示'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('独立路由悬停提示'), findsNothing);

      // 离开后再悬停可以重新显示
      await mouse.moveTo(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 150));

      // 2) 键盘聚焦打开，按 Escape 关闭且保持焦点不移动
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      focus.requestFocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('键盘聚焦提示'), findsOneWidget);
      expect(focus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('键盘聚焦提示'), findsNothing);
      expect(focus.hasFocus, isTrue);

      // 焦点未移走前不会重新弹出
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('键盘聚焦提示'), findsNothing);

      // 失焦后重新聚焦可再次弹出
      focus.unfocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      focus.requestFocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('键盘聚焦提示'), findsOneWidget);
    });
  });
}
