import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:aether_window/aether_window.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/services/github_oauth_helper.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/github_auth_dialog.dart';
import 'package:exmind/ui/left_global_sidebar.dart';
import 'package:exmind/ui/node_inspector.dart';
import 'package:exmind/ui/workbench_chrome.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_finders.dart';

class _FakeStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<String> getStorageDescription() async => '测试内存';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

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
    final prefix = '${projectId}__';
    _chats.removeWhere(
      (key, _) =>
          key.startsWith(prefix) ||
          (key != 'root' && nodeIds.contains(key)),
    );
  }

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

class _FakeAiService implements AiService {
  @override
  Future<String> testConnection(AiConfig config) async =>
      '连接成功（${config.model}，耗时 12ms）';

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async {
    return const AiDraftNode(
      title: '独立 App 上线计划',
      children: <AiDraftNode>[
        AiDraftNode(
          title: '产品与原型',
          children: <AiDraftNode>[
            AiDraftNode(title: '确定 MVP 核心场景', isTask: true),
          ],
        ),
        AiDraftNode(
          title: '研发与发布',
          children: <AiDraftNode>[
            AiDraftNode(title: '完成打包与商店上架', isTask: true),
          ],
        ),
      ],
    );
  }

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async {
    return const <AiDraftNode>[
      AiDraftNode(title: 'AI拆解子任务A', isTask: true),
      AiDraftNode(title: 'AI拆解子任务B', isTask: true),
    ];
  }

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) async {
    return '- 回复转化节点一\n- 回复转化节点二';
  }

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async {
    return '# $styleLabel\n- **S/T**：主导 ExMind 跨端导图研发\n- **R**：核心指标达成提速 100x';
  }

  @override
  void close() {}
}

void main() {
  testWidgets('单击零延迟立即选中节点，快速双击进入行内编辑', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    final stage2Finder = find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.text('阶段二：AI 差异化闭环'),
    );
    expect(stage2Finder, findsOneWidget);

    // 单击后仅推进一帧（不等待 300ms 双击超时），确认节点立即处于选中态
    await tester.tap(stage2Finder);
    await tester.pump();

    final stage2Card = tester.widget<NodeCard>(
      find.ancestor(of: stage2Finder, matching: find.byType(NodeCard)).first,
    );
    expect(stage2Card.isSelected, true);
    final canvasEditorFinder = find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.byType(TextField),
    );
    // 确认单击没有直接进入编辑模式
    expect(canvasEditorFinder, findsNothing);

    // 快速双击进入行内编辑
    await tester.tap(stage2Finder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(stage2Finder);
    await tester.pumpAndSettle();
    expect(canvasEditorFinder, findsOneWidget);
  });

  testWidgets('ExMind 工作台启动渲染示例导图并支持切换模式与新建子节点', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    expect(find.text('ExMind'), findsOneWidget);
    expect(find.text('ExMind 开发路线图'), findsWidgets);
    expect(find.text('阶段一：核心骨架'), findsOneWidget);
    expect(find.text('2/4'), findsOneWidget);

    // 切换到自由拖动模式（左下角极简双图标胶囊）
    final freeModeBtn = find.byKey(const ValueKey('layout_free_btn'));
    await tester.tap(freeModeBtn);
    await tester.pumpAndSettle();
    final freeSemantics = tester.widget<Semantics>(
      find.descendant(
        of: freeModeBtn,
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == '自由拖动',
        ),
      ),
    );
    expect(freeSemantics.properties.selected, true);

    // 点击顶部悬浮工具栏“新建子节点”
    await tester.tap(findExMindTooltip('新建子节点 (Tab)'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.byType(TextField),
      ),
      findsOneWidget,
    );
  });

  testWidgets('三标签检查器可切换形状/B联动Markdown/画布结构与配色方案，且零溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 默认收起右侧面板，点击右上角按钮弹簧滑入展开
    expect(find.byType(NodeInspector), findsNothing);
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();

    // 1. 样式页：切换形状为“菱形”，再点击“B”直接包裹 Markdown 粗体
    expect(find.text('样式'), findsOneWidget);
    expect(find.text('画布'), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);
    await tester.tap(find.text('菱形'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NodeInspector),
        matching: find.bySemanticsLabel('粗体'),
      ),
    );
    await tester.pumpAndSettle();

    // 2. 画布页：切换配色方案为“晨曦”，结构依次切换“括号图”与“组织结构图”
    await tester.tap(find.text('画布'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('晨曦'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('括号图'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('组织结构图'));
    await tester.pumpAndSettle();

    // 3. 详情页：写入多行 Markdown 正文并验证无异常溢出
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AetherTextField).first,
        matching: find.byType(EditableText),
      ),
      '## 多行主标题\n- **要点一**\n- <u>下划线项</u>',
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('多行主标题'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('要点一'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('双击改名后点击空白画布会保存内容，且编辑与菜单打开时 Delete 不会误删节点',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    final stage2Finder = find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.text('阶段二：AI 差异化闭环'),
    );
    final canvasEditorFinder = find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.byType(TextField),
    );
    // 双击进入行内编辑
    await tester.tap(stage2Finder);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(stage2Finder);
    await tester.pumpAndSettle();
    expect(canvasEditorFinder, findsOneWidget);

    await tester.enterText(canvasEditorFinder, '已保存的新标题');
    // 编辑中按 Delete 不应删除节点
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(canvasEditorFinder, findsOneWidget);

    // 点击空白画布应提交并保存修改后的标题
    await tester.tapAt(const Offset(100, 120));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('已保存的新标题'),
      ),
      findsOneWidget,
    );
    expect(canvasEditorFinder, findsNothing);

    // 打开顶部项目下拉菜单，按 Delete 不应删除背后选中的节点
    await tester.tap(
      find.descendant(
        of: find.byType(AetherButton),
        matching: find.text('ExMind 开发路线图'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('新建项目'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('已保存的新标题'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('AetherUI 弹簧滑入侧栏、分段切换、开关与 Toast 提示可正常工作', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 记录展开前根节点在屏幕上的横向位置，展开侧栏后画布应整体左移而不是被侧栏侵入
    final rootCardFinder = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('ExMind 开发路线图'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;
    final rootLeftBefore = tester.getRect(rootCardFinder).left;

    // 默认收起，展开后呈现 AetherSidePanel 弹簧滑入侧栏且画布同步左移
    expect(find.byType(NodeInspector), findsNothing);
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(NodeInspector), findsOneWidget);
    await tester.pumpAndSettle();

    final rootLeftAfter = tester.getRect(rootCardFinder).left;
    expect(rootLeftAfter, lessThan(rootLeftBefore - 60));

    // 顶部右侧圆形按钮组必须留在画布区域内（在右侧边栏左侧，不叠在侧栏上）
    final rightPillRect = tester.getRect(
      find.byType(WorkbenchRightHeaderPill).first,
    );
    final inspectorRect = tester.getRect(find.byType(NodeInspector));
    expect(rightPillRect.right, lessThanOrEqualTo(inspectorRect.left));

    expect(find.byType(AetherSegmentedControl<int>), findsOneWidget);

    // 切到“画布”页验证 AetherSwitch，再切回“样式”页测试重设 Toast
    await tester.tap(find.text('画布'));
    await tester.pumpAndSettle();
    expect(find.byType(AetherSwitch), findsWidgets);
    await tester.tap(find.text('样式'));
    await tester.pumpAndSettle();

    // 修改节点形状启用“重设样式”，滚到底部点击后应弹出 Aether Toast
    await tester.tap(find.text('菱形'));
    await tester.pumpAndSettle();
    final inspectorScroll = find
        .descendant(
          of: find.byType(NodeInspector),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('重设样式'),
      250,
      scrollable: inspectorScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重设样式'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('已恢复默认样式'), findsOneWidget);

    // 推进超过 4 秒让 Toast 自动收起，避免测试结束残留 Timer
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('已恢复默认样式'), findsNothing);

    // 点击收起按钮后弹簧滑出并卸除侧栏
    await tester.tap(findExMindTooltip('收起右侧面板'));
    await tester.pumpAndSettle();
    expect(find.byType(NodeInspector), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('默认开启 AetherSurfaceLab 光影，设置页可切换风格预设且命令面板可用',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 默认开启立体光影质感（轻柔预设）
    expect(
      AetherSurfaceLab.maybeOf(tester.element(find.byType(MindMapCanvas))),
      isNotNull,
    );

    // 点击顶部搜索按钮打开 AetherCommandPalette
    await tester.tap(findExMindTooltip('快捷搜索定位 (Ctrl+K)'));
    await tester.pumpAndSettle();
    expect(find.text('外观与光影设置'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // 打开设置页并切换到“外观与光影”分类测试统一光影风格选择器
    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings_nav_appearance')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('表面光影风格'));
    await tester.pumpAndSettle();
    expect(find.text('表面光影风格'), findsOneWidget);

    final styleSelector = find.byKey(const ValueKey('surface_style_selector'));
    expect(styleSelector, findsOneWidget);

    await tester.tap(
      find.descendant(of: styleSelector, matching: find.text('纯平')),
    );
    await tester.pumpAndSettle();
    expect(
      AetherSurfaceLab.maybeOf(tester.element(styleSelector)),
      isNull,
    );

    await tester.tap(
      find.descendant(of: styleSelector, matching: find.text('标准')),
    );
    await tester.pumpAndSettle();
    expect(
      AetherSurfaceLab.maybeOf(tester.element(styleSelector)),
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('顶栏三组悬浮布局、选中节点加号按钮与右下计数缩放胶囊正常且无溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 右下角主题计数与缩放百分比
    expect(find.textContaining('主题:'), findsOneWidget);
    expect(find.textContaining('%'), findsOneWidget);

    // 顶部三块浮岛必须按内容紧凑包裹，保留大片空白标题栏区域供 Windows 拖拽窗口
    final leftPillBox = tester.getRect(
      find.byType(WorkbenchLeftHeaderPill).first,
    );
    final centerPillBox = tester.getRect(
      find.byType(WorkbenchCenterToolbarPill).first,
    );
    final rightPillBox = tester.getRect(
      find.byType(WorkbenchRightHeaderPill).first,
    );
    expect(centerPillBox.left - leftPillBox.right, greaterThan(120));
    expect(rightPillBox.left - centerPillBox.right, greaterThan(120));

    // 选中根节点旁边出现子节点“+”悬浮按钮，点击可直接新建并进入编辑
    final addChildBtn = find.byKey(const ValueKey('quick_add_child'));
    expect(addChildBtn, findsOneWidget);
    await tester.tap(addChildBtn);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.byType(TextField),
      ),
      findsOneWidget,
    );
    // 退出编辑后验证窄窗口无溢出
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(1024, 700));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('节点文件附件支持添加、卡片徽章展示、移除与撤销恢复', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 点击顶部“节点备注与文件附件”直接滑入详情页
    await tester.tap(findExMindTooltip('节点备注与文件附件'));
    await tester.pumpAndSettle();
    expect(find.text('文件附件'), findsOneWidget);

    // 点击“添加链接或路径”弹窗并添加一个参考文档附件
    await tester.tap(findExMindTooltip('添加在线链接或手动粘贴路径'));
    await tester.pumpAndSettle();
    final dialogFields = find.descendant(
      of: find.byKey(const ValueKey('add_attachment_dialog')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(dialogFields.at(0), 'https://docs.flutter.dev/ui');
    await tester.enterText(dialogFields.at(1), 'Flutter 设计文档');
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('add_attachment_dialog')),
        matching: find.text('添加'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('文件附件 (1)'), findsOneWidget);
    expect(find.text('Flutter 设计文档'), findsOneWidget);

    // 移除附件后可通过顶部撤销恢复
    await tester.tap(findExMindTooltip('移除附件'));
    await tester.pumpAndSettle();
    expect(find.text('Flutter 设计文档'), findsNothing);

    await tester.tap(findExMindTooltip('撤销 (Ctrl+Z)'));
    await tester.pumpAndSettle();
    expect(find.text('Flutter 设计文档'), findsOneWidget);

    // 推进超过 4 秒让 Toast 自动收起，避免残留 Timer
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('右侧面板展开/收起动画中途仍可随时点击反转且多次开关稳定', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 1. 展开中途（仅推进 48ms）立即再次点击顶部切换按钮，应顺滑反转回关闭态
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pump(const Duration(milliseconds: 48));
    expect(find.byType(NodeInspector), findsOneWidget);

    await tester.tap(findExMindTooltip('收起右侧样式与详情面板'));
    await tester.pumpAndSettle();
    expect(find.byType(NodeInspector), findsNothing);

    // 2. 再次展开并完全展开后，再收起、再展开，验证不会卡死
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    expect(find.byType(NodeInspector), findsOneWidget);

    await tester.tap(findExMindTooltip('收起右侧样式与详情面板'));
    await tester.pump(const Duration(milliseconds: 48));
    // 收起中途立刻再点展开
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    expect(find.byType(NodeInspector), findsOneWidget);

    // 3. 模拟 Windows 窗口最小化瞬间高度塌缩，确认面板零溢出报错
    await tester.binding.setSurfaceSize(const Size(320, 28));
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('支持界面整体缩放调节（设置页滑块与快捷命令）且可一键恢复 100%',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 默认 100% 时逻辑视口等于窗口尺寸 1440x900
    final defaultMedia = MediaQuery.of(
      tester.element(find.byType(MindMapCanvas)),
    );
    expect(defaultMedia.size.width, closeTo(1440, 0.5));

    // 通过命令面板搜索并放大界面整体缩放 (+10%)
    await tester.tap(findExMindTooltip('快捷搜索定位 (Ctrl+K)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, '缩放');
    await tester.pumpAndSettle();
    await tester.tap(find.text('放大界面整体缩放 (+10%)'));
    await tester.pumpAndSettle();

    final scaledMedia = MediaQuery.of(
      tester.element(find.byType(MindMapCanvas)),
    );
    expect(scaledMedia.size.width, closeTo(1440 / 1.1, 1.0));

    // 打开设置页切换到「外观与光影」确认显示“界面整体缩放”与当前百分比 110%，点击 110% 恢复 100%
    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings_nav_appearance')));
    await tester.pumpAndSettle();
    expect(find.text('界面整体缩放'), findsOneWidget);
    expect(find.text('110%'), findsOneWidget);

    await tester.tap(find.text('110%'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);

    // 返回工作台确认缩放已恢复 100% 且无异常
    await tester.tap(find.bySemanticsLabel('返回工作台'));
    await tester.pumpAndSettle();
    final restoredMedia = MediaQuery.of(
      tester.element(find.byType(MindMapCanvas)),
    );
    expect(restoredMedia.size.width, closeTo(1440, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('内置 AI 助手支持设置页连接测试、一句话生成导图、节点拆解与回复转子节点',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ExMindApp(
        storage: _FakeStorage(),
        aiService: _FakeAiService(),
        initialAiConfig: const AiConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test-demo',
          model: 'deepseek-chat',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 打开设置页并点击左侧“AI 模型”分类测试连通性
    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings_nav_ai')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(find.textContaining('连接成功'), findsWidgets);
    // 推进 Toast 计时避免残留 Timer
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('返回工作台'));
    await tester.pumpAndSettle();

    // 2. 通过项目菜单打开“AI 一句话生成导图”并生成新项目
    await tester.tap(
      find.descendant(
        of: find.byType(AetherButton),
        matching: find.text('ExMind 开发路线图'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 一句话生成导图'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('ai_generate_project_dialog')),
        matching: find.byType(EditableText),
      ),
      '三个月做出独立效率应用并上线',
    );
    await tester.tap(find.text('生成导图'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('独立 App 上线计划'),
      ),
      findsOneWidget,
    );

    // 3. 点击顶部 AI 按钮打开右侧 AI 对话页，测试“一键拆解为子任务”和“回复转为子节点”
    await tester.tap(findExMindTooltip('AI 助手：拆解子任务与节点上下文对话'));
    await tester.pumpAndSettle();
    expect(find.text('一键拆解为子任务'), findsOneWidget);

    await tester.tap(find.text('一键拆解为子任务'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('AI拆解子任务A'),
      ),
      findsOneWidget,
    );

    // 发送快捷提问并将回复一键转为子节点
    await tester.tap(find.text('帮我拆解具体执行步骤'));
    await tester.pumpAndSettle();
    expect(find.text('转为子节点'), findsOneWidget);

    await tester.tap(find.text('转为子节点'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('回复转化节点一'),
      ),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('连续高频调节窗口尺寸与跨越 100% 缩放时保持画布状态不卸载且点击命中准确',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    final initialCanvasState = tester.state(find.byType(MindMapCanvas));

    // 模拟连续拖动窗口边缘高频改变尺寸
    const sizes = <Size>[
      Size(1380, 860),
      Size(1260, 800),
      Size(1120, 740),
      Size(980, 660),
      Size(1180, 760),
      Size(1440, 900),
    ];
    for (final size in sizes) {
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    // 画布状态实例保持原样未重建，且负坐标/平移后的节点点击仍精确命中
    expect(
      identical(tester.state(find.byType(MindMapCanvas)), initialCanvasState),
      true,
    );
    final stage2Finder = find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.text('阶段二：AI 差异化闭环'),
    );
    await tester.tap(stage2Finder);
    await tester.pump();
    final stage2Card = tester.widget<NodeCard>(
      find.ancestor(of: stage2Finder, matching: find.byType(NodeCard)).first,
    );
    expect(stage2Card.isSelected, true);

    // 跨越 100% 调节整体缩放（100% -> 110% -> 100%），画布 State 永不卸载重建
    await tester.tap(findExMindTooltip('快捷搜索定位 (Ctrl+K)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, '缩放');
    await tester.pumpAndSettle();
    await tester.tap(find.text('放大界面整体缩放 (+10%)'));
    await tester.pumpAndSettle();
    expect(
      identical(tester.state(find.byType(MindMapCanvas)), initialCanvasState),
      true,
    );

    await tester.tap(findExMindTooltip('快捷搜索定位 (Ctrl+K)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, '缩放');
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复界面整体缩放为 100%'));
    await tester.pumpAndSettle();
    expect(
      identical(tester.state(find.byType(MindMapCanvas)), initialCanvasState),
      true,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('外部 AI Harness 联动支持设置页模拟推送、节点克制状态徽条、详情页 TodoList 与解绑撤销',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 1. 进入设置页确认“本地 MCP”仅保留复制配置按钮，随后直接通过控制器绑定 Harness 会话
    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings_nav_mcp')));
    await tester.pumpAndSettle();
    expect(find.text('复制接入配置'), findsOneWidget);
    expect(find.text('模拟上报到当前节点'), findsNothing);

    final ctrl = tester.widget<WorkbenchPage>(find.byType(WorkbenchPage)).controller;
    final targetId = ctrl.selectedNodeId ?? ctrl.activeProject!.rootNodeId;
    ctrl.bindHarnessSession(
      nodeId: targetId,
      harnessName: 'Antigravity',
      sessionId: 'demo-session-01',
      sessionTitle: 'ExMind 阶段二联调对话',
      status: 'running',
      summary: '本地 MCP 联动：正在联调核心模块与单元测试',
      todos: const <HarnessTodoItem>[
        HarnessTodoItem(
          id: 't1',
          title: '读取导图节点上下文与备注',
          isDone: true,
          status: 'done',
        ),
        HarnessTodoItem(
          id: 't2',
          title: '实时推送当前执行 TodoList',
          isDone: false,
          status: 'in_progress',
        ),
        HarnessTodoItem(
          id: 't3',
          title: '完成后回写摘要并勾选节点',
          isDone: false,
          status: 'pending',
        ),
      ],
    );
    await tester.pumpAndSettle();

    // 2. 返回画布，根节点上出现克制 Harness 状态徽条（Antigravity + 1/3）
    await tester.tap(find.bySemanticsLabel('返回工作台'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('Antigravity'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('ExMind 阶段二联调对话'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('1/3'),
      ),
      findsOneWidget,
    );

    // 3. 点击节点上的 Harness 徽条展开详情页，验证 TodoList 与解绑/撤销
    await tester.tap(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('Antigravity'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('执行清单 (TodoList)'), findsOneWidget);
    expect(find.text('实时推送当前执行 TodoList'), findsOneWidget);

    await tester.tap(find.text('解绑'));
    await tester.pumpAndSettle();
    expect(find.text('执行清单 (TodoList)'), findsNothing);

    await tester.tap(findExMindTooltip('撤销 (Ctrl+Z)'));
    await tester.pumpAndSettle();
    expect(find.text('执行清单 (TodoList)'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows 原生窗口首次启动加载完成后立刻上报顶部全部 6 处可点击热区（无需先调尺寸）',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const channel = MethodChannel('exmind.test.aether_window');
    final recordedHitRegions = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        if (call.method == 'attach') return true;
        if (call.method == 'setHitRegions') {
          recordedHitRegions.add(call.arguments as Map<Object?, Object?>);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final windowController = AetherWindowController(channel: channel);
    expect(await windowController.attach(), true);

    await tester.pumpWidget(
      ExMindApp(
        storage: _FakeStorage(),
        windowController: windowController,
      ),
    );
    await tester.pumpAndSettle();

    expect(recordedHitRegions, isNotEmpty);
    final latest = recordedHitRegions.last;
    final rects = latest['interactiveRects'] as List<Object?>;
    // 顶部左/中/右三组浮岛 + 右上角最小化/最大化/关闭 3 键 = 6 个热区必须全部上报
    expect(rects.length, 6);
    for (final raw in rects) {
      final box = (raw as List<Object?>).cast<double>();
      expect(box[2] - box[0], greaterThan(20));
      expect(box[3] - box[1], greaterThan(20));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击空白画布取消选中，左键拖出框选多选，右键拖动平移画布', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    final rootFinder = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('ExMind 开发路线图'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;
    final stage2Finder = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('阶段二：AI 差异化闭环'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    // 1. 默认根节点选中，点击空白画布后应取消选中
    expect(tester.widget<NodeCard>(rootFinder).isSelected, true);
    await tester.tapAt(const Offset(40, 120));
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(rootFinder).isSelected, false);

    // 2. 左键从空白处拖动拉出选择框覆盖根节点与阶段二，应同时选中多个节点
    final rootRect = tester.getRect(rootFinder);
    final stage2Rect = tester.getRect(stage2Finder);
    final boxStart = Offset(
      (rootRect.left < stage2Rect.left ? rootRect.left : stage2Rect.left) - 40,
      (rootRect.top < stage2Rect.top ? rootRect.top : stage2Rect.top) - 40,
    );
    final boxEnd = Offset(
      (rootRect.right > stage2Rect.right ? rootRect.right : stage2Rect.right) +
          20,
      (rootRect.bottom > stage2Rect.bottom
              ? rootRect.bottom
              : stage2Rect.bottom) +
          20,
    );
    final marqueeGesture = await tester.startGesture(
      boxStart,
      kind: PointerDeviceKind.mouse,
    );
    await marqueeGesture.moveTo(boxEnd);
    await tester.pump();
    await marqueeGesture.up();
    await tester.pumpAndSettle();

    expect(tester.widget<NodeCard>(rootFinder).isSelected, true);
    expect(tester.widget<NodeCard>(stage2Finder).isSelected, true);
    expect(find.textContaining('已选:'), findsOneWidget);

    // 按 Esc 取消多选
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(rootFinder).isSelected, false);

    // 3. 右键拖动平移画布：根节点屏幕坐标随拖动偏移同步平移
    final beforePanCenter = tester.getCenter(rootFinder);
    final rightPan = await tester.startGesture(
      const Offset(80, 160),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await rightPan.moveBy(const Offset(120, 60));
    await tester.pump();
    await rightPan.up();
    await tester.pumpAndSettle();

    final afterPanCenter = tester.getCenter(rootFinder);
    expect(afterPanCenter.dx - beforePanCenter.dx, closeTo(120, 8));
    expect(afterPanCenter.dy - beforePanCenter.dy, closeTo(60, 8));
    expect(tester.takeException(), isNull);
  });

  testWidgets('支持 Ctrl 加减选、Shift 连续区间选与多选后批量编辑样式并一步撤销', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    Finder cardFor(String text) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(text),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    final t1 = cardFor('搭建工程与卡片式存档');
    final t2 = cardFor('无限画布与滚轮缩放');
    final t3 = cardFor('体验双模式节点拖动');
    final t4 = cardFor('试用快捷键与撤销重做');

    // 1. 先单选 t1，再按住 Ctrl 单击 t3（验证不会按下+松开双重抵消）
    await tester.tap(t1);
    await tester.pump();
    expect(tester.widget<NodeCard>(t1).isSelected, true);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(t3);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(tester.widget<NodeCard>(t1).isSelected, true);
    expect(tester.widget<NodeCard>(t3).isSelected, true);
    expect(tester.widget<NodeCard>(t2).isSelected, false);

    // 2. 再次按住 Ctrl 单击 t3 取消选中 t3
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(t3);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.widget<NodeCard>(t3).isSelected, false);

    // 3. 按住 Shift 单击 t4，连续选中同级区间 t1..t4（共 4 个节点）
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(t4);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(tester.widget<NodeCard>(t1).isSelected, true);
    expect(tester.widget<NodeCard>(t2).isSelected, true);
    expect(tester.widget<NodeCard>(t3).isSelected, true);
    expect(tester.widget<NodeCard>(t4).isSelected, true);

    // 4. 展开右侧样式面板，验证批量模式提示，一键改为“菱形”并验证 4 个节点同步更新且可一步撤销
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    expect(find.text('已多选 4 个节点（批量样式编辑）'), findsOneWidget);

    await tester.tap(find.text('菱形'));
    await tester.pumpAndSettle();

    expect(tester.widget<NodeCard>(t1).node.style.shape, NodeShape.diamond);
    expect(tester.widget<NodeCard>(t2).node.style.shape, NodeShape.diamond);
    expect(tester.widget<NodeCard>(t3).node.style.shape, NodeShape.diamond);
    expect(tester.widget<NodeCard>(t4).node.style.shape, NodeShape.diamond);

    // 一步撤销恢复全部 4 个节点
    await tester.tap(findExMindTooltip('撤销 (Ctrl+Z)'));
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(t1).node.style.shape, isNull);
    expect(tester.widget<NodeCard>(t4).node.style.shape, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('支持方向键导航、大纲快捷键、双击空白新建自由主题与空白处右键菜单', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    Finder cardFor(String text) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(text),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    // 1. 方向键：默认选中根节点，按 → 进入右侧一级分支，按 ← 返回根节点
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(cardFor('ExMind 开发路线图')).isSelected, false);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(cardFor('ExMind 开发路线图')).isSelected, true);

    // 2. 选中阶段一后按 Ctrl+/ 折叠分支，再按 Ctrl+/ 展开
    await tester.tap(cardFor('阶段一：核心骨架'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(cardFor('阶段一：核心骨架')).node.isCollapsed, true);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(cardFor('阶段一：核心骨架')).node.isCollapsed, false);

    // 3. Ctrl+A 全选可见节点（示例导图默认共 14 个节点）
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.textContaining('已选: 14'), findsOneWidget);

    // 4. 双击空白画布创建独立「自由主题」（EdgeStyle.none）
    const blankSpot = Offset(120, 220);
    await tester.tapAt(blankSpot);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(blankSpot);
    await tester.pumpAndSettle();

    // 按 Enter 提交默认标题“自由主题”
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final floatingCard = tester.widget<NodeCard>(cardFor('自由主题'));
    expect(floatingCard.node.isFreePositioned, true);
    expect(floatingCard.node.style.edgeStyle, EdgeStyle.none);

    // 5. 空白处短按右键弹出画布菜单并可执行“折叠到一级分支”
    final rightClick = await tester.startGesture(
      const Offset(80, 420),
      buttons: kSecondaryMouseButton,
    );
    await rightClick.up();
    await tester.pumpAndSettle();
    expect(find.text('在此添加自由主题'), findsOneWidget);
    expect(find.text('折叠到一级分支'), findsOneWidget);

    await tester.tap(find.text('折叠到一级分支'));
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(cardFor('阶段一：核心骨架')).node.isCollapsed, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('外部粘贴 Markdown 弹出「按原文粘贴 / 自动分段粘贴」选择框并支持内部子树复制粘贴',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String mockClipboardText = '# 研发计划\n- 需求评审\n  - 确认边界\n- 开发联调';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': mockClipboardText};
        }
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          mockClipboardText = args['text'] as String? ?? '';
          return null;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 1. 选中“阶段二”，按 Ctrl+V 弹出 Markdown 选择框，先测试“自动分段粘贴”
    final stage2 = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('阶段二：AI 差异化闭环'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;
    await tester.tap(stage2);
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.text('选择 Markdown 粘贴方式'), findsOneWidget);
    expect(find.byKey(const ValueKey('paste_markdown_split_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('paste_markdown_raw_btn')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('paste_markdown_split_btn')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(MindMapCanvas), matching: find.text('研发计划')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(MindMapCanvas), matching: find.text('确认边界')),
      findsOneWidget,
    );

    // 2. 再次按 Ctrl+V 测试“按原文粘贴”
    await tester.tap(stage2);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('paste_markdown_raw_btn')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.byWidgetPredicate(
          (w) => w is NodeCard && w.node.title == mockClipboardText,
        ),
      ),
      findsOneWidget,
    );

    // 3. 测试内部 Ctrl+C / Ctrl+V 复制整棵子树（不弹 Markdown 弹窗）
    await tester.tap(stage2);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    final stage3 = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('阶段三：跨端与成果归档'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;
    await tester.tap(stage3);
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.text('选择 Markdown 粘贴方式'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('阶段二：AI 差异化闭环'),
      ),
      findsNWidgets(2),
    );

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页写备注后直接点画布切换节点或关闭面板不会丢失未保存内容', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    Finder cardFor(String text) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(text),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    // 1. 选中“阶段一”，打开右侧详情页
    await tester.tap(cardFor('阶段一：核心骨架'));
    await tester.pumpAndSettle();
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();

    // 2. 滚动到上下文备注框并直接输入新内容，不失焦直接点击画布上的“阶段二”切换节点
    final detailsScroll = find
        .descendant(
          of: find.byType(NodeInspector),
          matching: find.byType(Scrollable),
        )
        .first;
    final noteField = find.byWidgetPredicate(
      (w) =>
          w is AetherTextField &&
          (w.hintText?.contains('写下想法') ?? false),
    );
    await tester.scrollUntilVisible(
      noteField,
      240,
      scrollable: detailsScroll,
    );
    await tester.pumpAndSettle();
    expect(noteField, findsOneWidget);
    await tester.tap(noteField);
    await tester.pump();
    await tester.enterText(noteField, '未失焦直接切换节点也要保留的备注');
    await tester.pump();

    await tester.tap(cardFor('阶段二：AI 差异化闭环'));
    await tester.pumpAndSettle();

    // 3. 验证“阶段一”的备注已被可靠保存（未静默丢失）
    final stage1Card = tester.widget<NodeCard>(cardFor('阶段一：核心骨架'));
    expect(stage1Card.node.note, '未失焦直接切换节点也要保留的备注');

    // 4. 在“阶段二”输入备注后直接点击关闭右侧面板，同样应可靠保存
    await tester.scrollUntilVisible(
      noteField,
      240,
      scrollable: detailsScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(noteField);
    await tester.pump();
    await tester.enterText(noteField, '直接关闭面板也保留的备注');
    await tester.pump();

    await tester.tap(findExMindTooltip('收起右侧面板'));
    await tester.pumpAndSettle();
    final stage2Card = tester.widget<NodeCard>(cardFor('阶段二：AI 差异化闭环'));
    expect(stage2Card.node.note, '直接关闭面板也保留的备注');
    expect(tester.takeException(), isNull);
  });

  testWidgets('左侧可收起全局导航栏支持大纲筛选定位、AI 监视汇总与资料库聚合及 Ctrl+\\ 开关',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 1. 先给节点挂载一条 Harness 会话与一条在线链接附件，便于测试 AI 监视与资料页
    final ctrl = tester.widget<WorkbenchPage>(find.byType(WorkbenchPage)).controller;
    final targetId = ctrl.selectedNodeId ?? ctrl.activeProject!.rootNodeId;
    ctrl.bindHarnessSession(
      nodeId: targetId,
      harnessName: 'Antigravity',
      sessionId: 'demo-session-01',
      sessionTitle: 'ExMind 阶段二联调对话',
      status: 'running',
      summary: '本地 MCP 联动：正在联调核心模块与单元测试',
      todos: const <HarnessTodoItem>[
        HarnessTodoItem(
          id: 't1',
          title: '读取导图节点上下文与备注',
          isDone: true,
          status: 'done',
        ),
        HarnessTodoItem(
          id: 't2',
          title: '实时推送当前执行 TodoList',
          isDone: false,
          status: 'in_progress',
        ),
        HarnessTodoItem(
          id: 't3',
          title: '完成后回写摘要并勾选节点',
          isDone: false,
          status: 'pending',
        ),
      ],
    );
    await tester.pumpAndSettle();

    // 打开右侧详情页添加一个在线资料链接
    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    await tester.tap(findExMindTooltip('添加在线链接或手动粘贴路径'));
    await tester.pumpAndSettle();
    final dialogFields = find.descendant(
      of: find.byKey(const ValueKey('add_attachment_dialog')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(dialogFields.first, 'https://example.com/spec');
    await tester.enterText(dialogFields.last, '架构设计规范');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    await tester.tap(findExMindTooltip('收起右侧面板'));
    await tester.pumpAndSettle();

    // 2. 点击左上角按钮展开左侧全局导航栏，验证「大纲」筛选与单击定位
    await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('outline_search_field')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('outline_search_field')),
      '内置本地 MCP',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find
          .descendant(
            of: find.byType(LeftGlobalSidebar),
            matching: find.text('内置本地 MCP 与 Hook 服务'),
          )
          .first,
    );
    await tester.pumpAndSettle();

    // 3. 切到「AI 监视」标签，能看到实时绑定的 Antigravity 会话与 Todo 进度
    await tester.tap(find.text('AI 监视'));
    await tester.pumpAndSettle();
    expect(find.text('ExMind 阶段二联调对话'), findsWidgets);
    expect(find.text('1/3'), findsWidgets);

    // 4. 切到「资料」标签，能汇总看到刚才挂载的“架构设计规范”
    await tester.tap(find.text('资料'));
    await tester.pumpAndSettle();
    expect(find.text('架构设计规范'), findsOneWidget);

    // 5. 点击关闭按钮收起左侧栏，再用 Ctrl+\ 重新展开
    await tester.tap(find.byKey(const ValueKey('close_left_sidebar_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('close_left_sidebar_btn')), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('close_left_sidebar_btn')), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('支持星级核心交付物、自定义键值属性、跨项目成果汇总页与 AI STAR 总结', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ExMindApp(
        storage: _FakeStorage(),
        aiService: _FakeAiService(),
        initialAiConfig: const AiConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test-demo',
          model: 'deepseek-chat',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 选中“阶段二”，打开右侧详情页标星为“核心交付物 ★”并添加自定义属性（指标 = 提速 100x）
    final stage2Finder = find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.text('阶段二：AI 差异化闭环'),
    );
    await tester.tap(stage2Finder);
    await tester.pumpAndSettle();

    await tester.tap(findExMindTooltip('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('deliverable_switch')));
    await tester.pumpAndSettle();

    // 点击快捷预设属性「+ 指标」弹出键值编辑弹窗并保存
    await tester.tap(find.text('+ 指标'));
    await tester.pumpAndSettle();
    final propFields = find.descendant(
      of: find.byKey(const ValueKey('custom_prop_editor_dialog')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(propFields.last, '提速 100x');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    // 验证节点模型已标星并带上自定义属性
    final stage2Card = tester.widget<NodeCard>(
      find.ancestor(of: stage2Finder, matching: find.byType(NodeCard)).first,
    );
    expect(stage2Card.node.isDeliverable, true);
    expect(stage2Card.node.customProps['指标'], '提速 100x');

    // 2. 点击右上角星标按钮进入「跨项目核心交付物汇总 & AI STAR 总结」页
    await tester.tap(find.byKey(const ValueKey('open_deliverables_hub_btn')));
    await tester.pumpAndSettle();

    expect(find.text('跨项目核心交付物汇总 & AI STAR 总结'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('workbench_center_overlay_surface')),
        matching: find.text('阶段二：AI 差异化闭环'),
      ),
      findsOneWidget,
    );
    expect(find.text('指标: 提速 100x'), findsOneWidget);

    // 3. 测试离线导出 Markdown 与 AI 一键生成 STAR 总结
    await tester.tap(find.byKey(const ValueKey('export_offline_digest_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('跨项目核心交付物汇总'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('generate_star_summary_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('核心指标达成提速 100x'), findsOneWidget);

    // 4. 点击「定位」按钮返回工作台并定位回对应节点
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('定位'));
    await tester.pumpAndSettle();
    expect(find.byType(MindMapCanvas), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页与成果页作为画布中央悬浮层展开收起，画布上下文不卸载不重置且无残影', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 记录打开浮层前的画布 State、选中节点与坐标位置
    final canvasStateBefore = tester.state(find.byType(MindMapCanvas));
    final stage2Finder = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('阶段二：AI 差异化闭环'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;
    await tester.tap(stage2Finder);
    await tester.pumpAndSettle();
    final stage2RectBefore = tester.getRect(stage2Finder);

    // 1. 打开设置悬浮层：画布保留在底层且状态实例完全一致，浮层严格居中于画布内
    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();

    expect(find.byType(MindMapCanvas), findsOneWidget);
    expect(
      identical(tester.state(find.byType(MindMapCanvas)), canvasStateBefore),
      true,
    );
    final settingsSurface =
        find.byKey(const ValueKey('workbench_center_overlay_surface'));
    expect(settingsSurface, findsOneWidget);
    final surfaceRect = tester.getRect(settingsSurface);
    expect(surfaceRect.left, greaterThan(100));
    expect(surfaceRect.right, lessThan(1340));
    expect(surfaceRect.top, greaterThanOrEqualTo(24));
    expect(surfaceRect.bottom, lessThan(880));
    expect(surfaceRect.center.dx, closeTo(720, 4));

    // 打开浮层期间按 Delete 不会误删底层画布的选中节点
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(stage2Finder, findsOneWidget);

    // 按 Esc 平滑收起设置浮层，确认彻底卸载无残留遮罩且底层节点状态/位置不变
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(settingsSurface, findsNothing);
    expect(
      find.byKey(const ValueKey('workbench_center_overlay_scrim')),
      findsNothing,
    );
    expect(tester.widget<NodeCard>(stage2Finder).isSelected, true);
    expect(tester.getRect(stage2Finder), stage2RectBefore);

    // 2. 打开成果汇总悬浮层，验证画布仍在底层并支持点击外部遮罩收起且无残留
    await tester.tap(find.byKey(const ValueKey('open_deliverables_hub_btn')));
    await tester.pumpAndSettle();
    expect(
      identical(tester.state(find.byType(MindMapCanvas)), canvasStateBefore),
      true,
    );
    expect(find.text('跨项目核心交付物汇总 & AI STAR 总结'), findsOneWidget);
    final hubRect = tester.getRect(settingsSurface);
    expect(hubRect.left, greaterThan(60));
    expect(hubRect.center.dx, closeTo(720, 4));

    // 点击左侧外部遮罩区收起浮层
    await tester.tapAt(const Offset(20, 450));
    await tester.pumpAndSettle();
    expect(settingsSurface, findsNothing);
    expect(
      find.byKey(const ValueKey('workbench_center_overlay_scrim')),
      findsNothing,
    );
    expect(
      identical(tester.state(find.byType(MindMapCanvas)), canvasStateBefore),
      true,
    );
    expect(tester.widget<NodeCard>(stage2Finder).isSelected, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置浮层具备左侧分组分类导航与右侧内容两栏结构，切换分类归零且窄窗不溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();

    final navSidebar = find.byKey(const ValueKey('settings_category_sidebar'));
    final contentScroll = find.byKey(const ValueKey('settings_content_scroll'));
    expect(navSidebar, findsOneWidget);
    expect(contentScroll, findsOneWidget);
    expect(find.byType(MindMapCanvas), findsOneWidget);

    // 验证两栏几何关系（左栏在右侧内容区左边且不重叠）
    final navRect = tester.getRect(navSidebar);
    final contentRect = tester.getRect(contentScroll);
    expect(navRect.right, lessThanOrEqualTo(contentRect.left + 0.5));

    // 默认选中“通用与编辑”，显示对应真实设置项及顶部面包屑而不混入其他分类项
    final breadcrumb =
        find.byKey(const ValueKey('settings_category_breadcrumb'));
    expect(breadcrumb, findsOneWidget);
    expect(
      find.descendant(of: breadcrumb, matching: find.text('通用与编辑')),
      findsOneWidget,
    );
    expect(find.text('选中节点直接打字编辑'), findsOneWidget);
    expect(find.text('明暗主题'), findsNothing);
    expect(find.text('测试连接'), findsNothing);

    // 切换到“外观与光影”，确认合并后的主题、缩放、强调色与光影手感都在同一分区
    await tester.tap(find.byKey(const ValueKey('settings_nav_appearance')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: breadcrumb, matching: find.text('外观与光影')),
      findsOneWidget,
    );
    expect(find.text('明暗主题'), findsOneWidget);
    expect(find.text('界面整体缩放'), findsOneWidget);
    expect(find.text('强调色'), findsOneWidget);
    expect(find.text('表面光影风格'), findsOneWidget);
    expect(find.text('实时手感试玩区'), findsNothing);
    expect(find.text('高级手感与光影'), findsNothing);
    expect(find.text('选中节点直接打字编辑'), findsNothing);
    expect(find.text('AI 画布协作动效'), findsNothing);
    expect(find.text('测试连接'), findsNothing);

    await tester.drag(contentScroll, const Offset(0, -180));
    await tester.pumpAndSettle();

    // 切换到“AI 助手”，确认滚动归零并包含 AI 画布协作动效
    await tester.tap(find.byKey(const ValueKey('settings_nav_ai')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: breadcrumb, matching: find.text('AI 助手')),
      findsOneWidget,
    );
    expect(find.text('接口地址 (Base URL)'), findsOneWidget);
    expect(find.text('测试连接'), findsOneWidget);
    expect(find.text('表面光影风格'), findsNothing);
    final scrollPos = tester.widget<SingleChildScrollView>(contentScroll)
        .controller!
        .offset;
    expect(scrollPos, 0.0);

    // 切换到“本地 MCP”
    await tester.tap(find.byKey(const ValueKey('settings_nav_mcp')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: breadcrumb, matching: find.text('本地 MCP')),
      findsOneWidget,
    );
    expect(find.text('复制接入配置'), findsOneWidget);
    expect(find.text('模拟上报到当前节点'), findsNothing);
    expect(find.text('接口地址 (Base URL)'), findsNothing);

    // 窄窗口适配验证（700x560）：两栏布局仍成立，切换全部 6 类均零溢出异常
    await tester.binding.setSurfaceSize(const Size(700, 560));
    await tester.pumpAndSettle();
    for (final navKey in const <String>[
      'settings_nav_general',
      'settings_nav_appearance',
      'settings_nav_ai',
      'settings_nav_mcp',
      'settings_nav_cloud_sync',
      'settings_nav_privacy_about',
    ]) {
      final navFinder = find.byKey(ValueKey(navKey));
      await tester.ensureVisible(navFinder);
      await tester.tap(navFinder);
      await tester.pumpAndSettle();
      final narrowNav = tester.getRect(navSidebar);
      final narrowContent = tester.getRect(contentScroll);
      expect(narrowNav.width, greaterThanOrEqualTo(140));
      expect(narrowContent.width, greaterThanOrEqualTo(360));
      expect(narrowNav.right, lessThanOrEqualTo(narrowContent.left + 0.5));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('画布内联编辑支持 Ctrl+Enter 换行、实时撑高、Enter 提交、Esc 取消与 IME 保护',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    Finder stage2CardFinder() => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.textContaining('阶段二'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    // 1. 选中“阶段二”，按 F2 进入行内编辑，确认底部出现极简快捷键微提示
    await tester.tap(stage2CardFinder());
    await tester.pumpAndSettle();
    final initialHeight = tester.getRect(stage2CardFinder()).height;

    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inline_edit_hint')), findsOneWidget);

    final editorFinder = find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.byType(TextField),
    );
    expect(editorFinder, findsOneWidget);

    final textField = tester.widget<TextField>(editorFinder);
    final editCtrl = textField.controller!;
    editCtrl.value = const TextEditingValue(
      text: '阶段二第一行',
      selection: TextSelection.collapsed(offset: 6),
    );
    await tester.pump();

    // 2. 按 Ctrl+Enter 两次插入换行并输入第二、三行：不应提交退出，且编辑态卡片高度实时撑开
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(editorFinder, findsOneWidget);
    expect(editCtrl.text, '阶段二第一行\n');
    expect(editCtrl.selection.baseOffset, 7);

    editCtrl.value = const TextEditingValue(
      text: '阶段二第一行\n第二行详情',
      selection: TextSelection.collapsed(offset: 12),
    );
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    editCtrl.value = const TextEditingValue(
      text: '阶段二第一行\n第二行详情\n第三行补充',
      selection: TextSelection.collapsed(offset: 18),
    );
    await tester.pumpAndSettle();

    final expandedEditHeight = tester
        .getRect(find.ancestor(of: editorFinder, matching: find.byType(NodeCard)).first)
        .height;
    expect(expandedEditHeight, greaterThan(initialHeight + 16));

    // 3. IME 组词期间按 Enter 绝不意外提交退出编辑
    editCtrl.value = editCtrl.value.copyWith(
      composing: const TextRange(start: 15, end: 18),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editorFinder, findsOneWidget);

    // 清空 composing 后按 Enter 正式提交，并验证节点多行内容生效且高度增大、支持一步撤销
    editCtrl.value = editCtrl.value.copyWith(composing: TextRange.empty);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(editorFinder, findsNothing);
    expect(find.byKey(const ValueKey('inline_edit_hint')), findsNothing);
    final committedCard = tester.widget<NodeCard>(stage2CardFinder());
    expect(committedCard.node.title, '阶段二第一行\n第二行详情\n第三行补充');
    expect(tester.getRect(stage2CardFinder()).height, greaterThan(initialHeight + 16));

    // 4. 再次进入编辑修改内容后按 Esc 取消：恢复原多行文本且不产生多余撤销步
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pumpAndSettle();
    final editCtrl2 = tester.widget<TextField>(editorFinder).controller!;
    editCtrl2.text = '误输入的内容';
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editorFinder, findsNothing);
    expect(
      tester.widget<NodeCard>(stage2CardFinder()).node.title,
      '阶段二第一行\n第二行详情\n第三行补充',
    );

    // 一步撤销直接回到最原始的“阶段二：AI 差异化闭环”
    await tester.tap(findExMindTooltip('撤销 (Ctrl+Z)'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NodeCard>(stage2CardFinder()).node.title,
      '阶段二：AI 差异化闭环',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('ThemeMode.system 在深色系统亮度下点击一次即切换为 ThemeMode.light',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(() {
      tester.binding.setSurfaceSize(null);
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    });

    await tester.pumpWidget(ExMindApp(storage: _FakeStorage()));
    await tester.pumpAndSettle();

    // 先在设置中切换到「外观与光影」再切换为「跟随系统」（默认是浅色模式）
    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings_nav_appearance')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('跟随系统'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    final canvasCtx = tester.element(find.byType(MindMapCanvas));
    expect(Theme.of(canvasCtx).brightness, Brightness.dark);

    // 仅点击 1 次顶栏主题按钮即应切到浅色模式
    await tester.tap(findExMindTooltip('切换为浅色主题'));
    await tester.pumpAndSettle();

    expect(Theme.of(canvasCtx).brightness, Brightness.light);
    expect(tester.takeException(), isNull);
  });

  testWidgets('GitHubAuthDialog 取消正在进行的 Device Flow 轮询后会停止后续轮询且不覆盖 UI',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
      tester.binding.setSurfaceSize(null);
    });

    final pollCompleter = Completer<GitHubDevicePollResult>();
    final syncService = _StubDeviceFlowGitHubSyncService(pollCompleter);
    final oauthHelper = _StubDeviceFlowOAuthHelper();
    final ctrl = MindMapController(
      storage: _FakeStorage(),
      githubSyncService: syncService,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final aether = AppTheme.aetherData(brightness: Brightness.light);
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: AetherButton(
                    key: const ValueKey('open_gh_dialog_btn'),
                    label: '打开',
                    onPressed: () {
                      unawaited(
                        showGitHubAuthDialog(
                          context,
                          controller: ctrl,
                          oauthHelper: oauthHelper,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open_gh_dialog_btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('gh_oauth_client_id_input')),
        matching: find.byType(EditableText),
      ),
      'Ov23liTestClientId',
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('gh_device_flow_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ABCD-1234'), findsOneWidget);

    // 推进 2 秒触发第一次异步 poll（保持未完成状态）
    await tester.pump(const Duration(seconds: 2));
    expect(syncService.pollCount, 1);

    // 在轮询飞行途中点击「取消授权」
    await tester.tap(find.text('取消授权'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ABCD-1234'), findsNothing);

    // 随后让挂起的 poll 返回 failed/error，也不应报错或重启轮询
    pollCompleter.complete(
      const GitHubDevicePollResult(
        status: GitHubDevicePollStatus.failed,
        message: '不应出现的过期错误',
      ),
    );
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(milliseconds: 300));

    expect(syncService.pollCount, 1);
    expect(find.text('不应出现的过期错误'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _StubDeviceFlowGitHubSyncService extends GitHubSyncService {
  _StubDeviceFlowGitHubSyncService(this._pollCompleter);

  final Completer<GitHubDevicePollResult> _pollCompleter;
  int pollCount = 0;

  @override
  Future<GitHubDeviceCode> requestDeviceCode(
    String clientId, {
    String scope = 'repo',
  }) async {
    return const GitHubDeviceCode(
      deviceCode: 'dev_code_1',
      userCode: 'ABCD-1234',
      verificationUri: 'https://github.com/login/device',
      expiresIn: 600,
      interval: 2,
    );
  }

  @override
  Future<GitHubDevicePollResult> pollDeviceAccessToken({
    required String clientId,
    required String deviceCode,
  }) {
    pollCount++;
    return _pollCompleter.future;
  }
}

class _StubDeviceFlowOAuthHelper extends GitHubOAuthHelper {
  @override
  void cancelWebOAuthPopup() {}

  @override
  Future<bool> isGhCliAvailable() async => false;

  @override
  bool get isMobilePlatform => false;

  @override
  Future<bool> openUrlInBrowser(Uri uri) async => true;

  @override
  Future<String?> readGhCliToken() async => null;

  @override
  Future<GhCliWebLoginSession?> startGhCliWebLogin({
    required void Function(String userCode, String verificationUri) onCodeReady,
    void Function(String statusLine)? onStatus,
  }) async =>
      null;

  @override
  Future<String?> startWebOAuthPopup({
    required Uri loginUri,
    required String expectedOrigin,
    required String nonce,
    Duration timeout = const Duration(minutes: 5),
  }) async =>
      null;

  @override
  bool get supportsDeviceFlow => true;

  @override
  bool get supportsNativeBrowserOAuth => false;

  @override
  bool get supportsSystemBrowser => true;

  @override
  bool get supportsWebOAuthPopup => false;

  @override
  String get webOrigin => '';
}
