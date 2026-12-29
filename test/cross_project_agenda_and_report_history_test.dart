import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/local_storage_io.dart';
import 'package:exmind/storage/local_storage_web.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/deliverables_hub_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TrackingMemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};
  final Map<String, SavedDeliverableReport> reports =
      <String, SavedDeliverableReport>{};
  final Map<String, int> projectLoadCounts = <String, int>{};

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    projectLoadCounts[projectId] = (projectLoadCounts[projectId] ?? 0) + 1;
    return projects[projectId];
  }

  @override
  Future<void> saveProject(MindMapProject project) async {
    projects[project.id] = project;
  }

  @override
  Future<void> deleteProject(String projectId) async {
    projects.remove(projectId);
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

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
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final list = reports.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    reports[report.id] = report;
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    reports.remove(reportId);
  }

  @override
  Future<String> getStorageDescription() async => '内存测试仓库';
}

String _isoDate(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

MindMapProject _buildMultiSheetProjectA(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final overdue = _isoDate(today.subtract(const Duration(days: 2)));
  final todayStr = _isoDate(today);

  final sheet1Nodes = <String, MindNode>{
    'root': MindNode(
      id: 'root',
      title: '前端重构项目',
      childrenIds: const ['task_overdue', 'chk_s1'],
      updatedAt: now,
    ),
    'task_overdue': MindNode(
      id: 'task_overdue',
      parentId: 'root',
      title: '修复逾期构建脚本',
      isTask: true,
      isDone: false,
      dueDate: overdue,
      updatedAt: now,
    ),
    'chk_s1': MindNode(
      id: 'chk_s1',
      parentId: 'root',
      title: '发布前检查',
      kind: NodeKind.checklist,
      payload: NodePayload(
        checklistItems: const <NodeChecklistItem>[
          NodeChecklistItem(id: 'c1', text: '核对图标资源', isDone: false),
        ],
      ),
      updatedAt: now,
    ),
  };

  final sheet2Nodes = <String, MindNode>{
    'root_s2': MindNode(
      id: 'root_s2',
      title: '排期画布',
      childrenIds: const ['task_today_s2'],
      updatedAt: now,
    ),
    'task_today_s2': MindNode(
      id: 'task_today_s2',
      parentId: 'root_s2',
      title: '次画布今日上线评审',
      isTask: true,
      isDone: false,
      dueDate: todayStr,
      updatedAt: now,
    ),
  };

  return MindMapProject(
    id: 'proj_a',
    name: '前端重构项目',
    rootNodeId: 'root',
    nodes: sheet1Nodes,
    activeSheetId: 'sheet_1',
    sheets: <MindCanvasSheet>[
      MindCanvasSheet(
        id: 'sheet_1',
        title: '主画布',
        rootNodeId: 'root',
        nodes: sheet1Nodes,
      ),
      MindCanvasSheet(
        id: 'sheet_2',
        title: '排期画布',
        rootNodeId: 'root_s2',
        nodes: sheet2Nodes,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

MindMapProject _buildProjectB(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final thisWeekStr = _isoDate(today.add(const Duration(days: 3)));
  final lastWeekTime = today.subtract(const Duration(days: 8));
  final oldTime = DateTime(now.year, now.month - 2, 10);

  final sheet1Nodes = <String, MindNode>{
    'root_b1': MindNode(
      id: 'root_b1',
      title: '后端引擎项目',
      childrenIds: const ['task_week_b', 'done_task_b', 'starred_old_b'],
      updatedAt: now,
    ),
    'task_week_b': MindNode(
      id: 'task_week_b',
      parentId: 'root_b1',
      title: '本周压测报告整理',
      isTask: true,
      isDone: false,
      dueDate: thisWeekStr,
      updatedAt: now,
    ),
    'done_task_b': MindNode(
      id: 'done_task_b',
      parentId: 'root_b1',
      title: '完成索引压缩优化',
      isTask: true,
      isDone: true,
      isDeliverable: false,
      updatedAt: now,
    ),
    'starred_old_b': MindNode(
      id: 'starred_old_b',
      parentId: 'root_b1',
      title: '早期核心架构里程碑',
      isDeliverable: true,
      updatedAt: oldTime,
    ),
  };

  final sheet2Nodes = <String, MindNode>{
    'root_b2': MindNode(
      id: 'root_b2',
      title: 'Agent 协作画布',
      childrenIds: const ['agent_waiting_b', 'agent_done_b'],
      updatedAt: now,
    ),
    'agent_waiting_b': MindNode(
      id: 'agent_waiting_b',
      parentId: 'root_b2',
      title: '等待 Agent 确认接口契约',
      harness: HarnessBinding(
        harnessName: 'Codex',
        sessionId: 'sess_wait_01',
        sessionTitle: '契约联调',
        status: 'waiting',
        updatedAt: now,
      ),
      updatedAt: now,
    ),
    'agent_done_b': MindNode(
      id: 'agent_done_b',
      parentId: 'root_b2',
      title: '自动生成压测基准',
      isDeliverable: false,
      harness: HarnessBinding(
        harnessName: 'Codex',
        sessionId: 'sess_done_02',
        sessionTitle: '压测脚本',
        status: 'done',
        summary: '已跑通 10k QPS 基准测试，P99 延迟下降 38%',
        updatedAt: lastWeekTime,
      ),
      updatedAt: lastWeekTime,
    ),
  };

  return MindMapProject(
    id: 'proj_b',
    name: '后端引擎项目',
    rootNodeId: 'root_b1',
    nodes: sheet1Nodes,
    activeSheetId: 'sheet_b1',
    sheets: <MindCanvasSheet>[
      MindCanvasSheet(
        id: 'sheet_b1',
        title: '核心模块',
        rootNodeId: 'root_b1',
        nodes: sheet1Nodes,
      ),
      MindCanvasSheet(
        id: 'sheet_b2',
        title: 'Agent 协作画布',
        rootNodeId: 'root_b2',
        nodes: sheet2Nodes,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('Cross-project todo cache & multi-category deliverables', () {
    test('loadAllProjectsTodos 复用 mtime 缓存并在重命名/删除后失效', () async {
      final now = DateTime.now();
      final storage = _TrackingMemStorage();
      final projA = _buildMultiSheetProjectA(now);
      final projB = _buildProjectB(now);
      await storage.saveProject(projA);
      await storage.saveProject(projB);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: projA.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: projA.id,
              name: projA.name,
              updatedAt: projA.updatedAt,
              nodeCount: projA.nodes.length,
            ),
            ProjectSummary(
              id: projB.id,
              name: projB.name,
              updatedAt: projB.updatedAt,
              nodeCount: projB.nodes.length,
            ),
          ],
        ),
      );

      final ctrl = MindMapController(storage: storage, persistAppearance: false);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      storage.projectLoadCounts.clear();

      final first = await ctrl.loadAllProjectsTodos();
      expect(storage.projectLoadCounts['proj_b'], 1);
      expect(first.any((e) => e.nodeId == 'task_overdue'), isTrue);
      expect(first.any((e) => e.nodeId == 'task_today_s2'), isTrue);
      expect(first.any((e) => e.nodeId == 'task_week_b'), isTrue);
      expect(
        first.any(
          (e) =>
              e.nodeId == 'agent_waiting_b' &&
              e.kind == CrossProjectTodoKind.agentWaiting,
        ),
        isTrue,
      );

      // 第二次调用应命中 mtime 缓存，不重复读取 proj_b
      await ctrl.loadAllProjectsTodos();
      expect(storage.projectLoadCounts['proj_b'], 1);

      // 重命名 proj_b 后缓存失效，重新读取一次
      await ctrl.renameProject('proj_b', '后端引擎项目 v2');
      storage.projectLoadCounts.clear();
      final afterRename = await ctrl.loadAllProjectsTodos();
      expect(storage.projectLoadCounts['proj_b'], 1);
      expect(
        afterRename.any((e) => e.projectName == '后端引擎项目 v2'),
        isTrue,
      );

      // 删除 proj_b 后其条目不再出现
      await ctrl.deleteProject('proj_b');
      final afterDelete = await ctrl.loadAllProjectsTodos();
      expect(afterDelete.any((e) => e.projectId == 'proj_b'), isFalse);
    });

    test('loadAllProjectsDeliverables 支持按分类汇总标星交付物、已完成任务与 Agent 成果',
        () async {
      final now = DateTime.now();
      final storage = _TrackingMemStorage();
      final projA = _buildMultiSheetProjectA(now);
      final projB = _buildProjectB(now);
      await storage.saveProject(projA);
      await storage.saveProject(projB);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: projA.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: projA.id,
              name: projA.name,
              updatedAt: projA.updatedAt,
              nodeCount: projA.nodes.length,
            ),
            ProjectSummary(
              id: projB.id,
              name: projB.name,
              updatedAt: projB.updatedAt,
              nodeCount: projB.nodes.length,
            ),
          ],
        ),
      );

      final ctrl = MindMapController(storage: storage, persistAppearance: false);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      // 默认仅返回标星核心交付物（保持向后兼容）
      final starredOnly = await ctrl.loadAllProjectsDeliverables();
      expect(starredOnly.map((e) => e.nodeId), contains('starred_old_b'));
      expect(starredOnly.length, 1);

      // 开启三类汇总后，包含标星交付物、未标星已完成任务与 Agent 成果
      final allCategories = await ctrl.loadAllProjectsDeliverables(
        includeDeliverables: true,
        includeCompletedTasks: true,
        includeAgentOutcomes: true,
      );
      final ids = allCategories.map((e) => e.nodeId).toSet();
      expect(ids, containsAll(<String>[
        'starred_old_b',
        'done_task_b',
        'agent_done_b',
      ]));

      final agentItem =
          allCategories.firstWhere((e) => e.nodeId == 'agent_done_b');
      expect(agentItem.sheetId, 'sheet_b2');
      expect(agentItem.isAgentOutcome, isTrue);

      final digest = ctrl.buildDeliverablesMarkdownDigest(allCategories);
      expect(digest, contains('完成索引压缩优化'));
      expect(digest, contains('自动生成压测基准'));
      expect(digest, contains('P99 延迟下降 38%'));
    });
  });

  group('Persistent report history storage (IO & Web)', () {
    test('IoProjectStorageRepository 持久化读写与删除历史报告', () async {
      final tempDir = await Directory.systemTemp.createTemp('exmind_reports_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final repo1 = IoProjectStorageRepository(rootDir: tempDir);
      final older = SavedDeliverableReport(
        id: 'rep_1',
        title: '离线 Markdown · 上周',
        styleLabel: '离线 Markdown',
        dateRangeLabel: '上周',
        sourceCount: 3,
        markdown: '# 上周汇总\n- A',
        createdAt: DateTime.utc(2026, 12, 20, 10, 0),
      );
      final newer = SavedDeliverableReport(
        id: 'rep_2',
        title: '周/月报复盘 · 本周',
        styleLabel: '周/月报复盘',
        dateRangeLabel: '本周',
        sourceCount: 5,
        markdown: '# 本周复盘\n- B',
        createdAt: DateTime.utc(2026, 12, 28, 18, 30),
      );
      await repo1.saveReportHistory(older);
      await repo1.saveReportHistory(newer);

      // 模拟重启：新建 IoProjectStorageRepository 实例读取
      final repo2 = IoProjectStorageRepository(rootDir: tempDir);
      final loaded = await repo2.loadReportHistory();
      expect(loaded.length, 2);
      expect(loaded.first.id, 'rep_2');
      expect(loaded.last.id, 'rep_1');
      expect(loaded.first.markdown, '# 本周复盘\n- B');

      await repo2.deleteReportHistory('rep_2');
      final afterDelete = await repo2.loadReportHistory();
      expect(afterDelete.map((e) => e.id), <String>['rep_1']);
    });

    test('WebProjectStorageRepository 持久化读写与删除历史报告', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final repo1 = WebProjectStorageRepository();
      final report = SavedDeliverableReport(
        id: 'rep_web_1',
        title: '离线 Markdown · 本月',
        styleLabel: '离线 Markdown',
        dateRangeLabel: '本月',
        sourceCount: 4,
        markdown: '# 本月成果\n- Web 持久化测试',
        createdAt: DateTime.utc(2026, 12, 29, 9, 0),
      );
      await repo1.saveReportHistory(report);

      final repo2 = WebProjectStorageRepository();
      final loaded = await repo2.loadReportHistory();
      expect(loaded.length, 1);
      expect(loaded.first, report);

      await repo2.deleteReportHistory('rep_web_1');
      expect(await repo2.loadReportHistory(), isEmpty);
    });
  });

  group('UI: Multi-sheet sidebar, cross-project Agenda & DeliverablesHubPage', () {
    testWidgets('待办侧栏汇总多画布、切换全部日程分组并支持跨项目跨画布跳转', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now();
      final storage = _TrackingMemStorage();
      final projA = _buildMultiSheetProjectA(now);
      final projB = _buildProjectB(now);
      await storage.saveProject(projA);
      await storage.saveProject(projB);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: projA.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: projA.id,
              name: projA.name,
              updatedAt: projA.updatedAt,
              nodeCount: projA.nodes.length,
            ),
            ProjectSummary(
              id: projB.id,
              name: projB.name,
              updatedAt: projB.updatedAt,
              nodeCount: projB.nodes.length,
            ),
          ],
        ),
      );

      await tester.pumpWidget(ExMindApp(storage: storage));
      await tester.pumpAndSettle();

      // 展开左侧 Todo 悬浮侧栏
      await tester.tap(find.byKey(const ValueKey('project_todo_floating_pill')));
      await tester.pumpAndSettle();

      final panel = find.byKey(const ValueKey('project_todo_floating_panel'));
      expect(panel, findsOneWidget);

      // 当前项目模式应显示主画布与次画布（排期画布）的全部待办
      expect(
        find.descendant(of: panel, matching: find.text('修复逾期构建脚本')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('次画布今日上线评审')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.textContaining('排期画布')),
        findsOneWidget,
      );

      // 点击次画布任务：自动切到排期画布
      await tester.tap(
        find.descendant(of: panel, matching: find.text('次画布今日上线评审')),
      );
      await tester.pumpAndSettle();
      expect(find.text('次画布今日上线评审'), findsWidgets);

      // 切换至「全部日程」模式，验证 4 个日程分组
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('todo_scope_switcher')),
          matching: find.text('全部日程'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('agenda_section_overdue')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('agenda_section_today')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('agenda_section_thisWeek')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('agenda_section_waitingOnAgent')),
        findsOneWidget,
      );

      // 点击非活动项目 B 次画布中的「等待 Agent 确认接口契约」条目 -> 自动切换项目与画布
      await tester.tap(
        find.descendant(of: panel, matching: find.text('等待 Agent 确认接口契约')),
      );
      await tester.pumpAndSettle();
      expect(find.text('后端引擎项目'), findsWidgets);
      expect(find.text('Agent 协作画布'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DeliverablesHubPage 支持时间范围筛选、分类开关与报告历史持久化',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Mock clipboard to avoid platform channel errors
      final clipboardCalls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>?;
            clipboardCalls.add(args?['text']?.toString() ?? '');
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      final now = DateTime.now();
      final storage = _TrackingMemStorage();
      final projA = _buildMultiSheetProjectA(now);
      final projB = _buildProjectB(now);
      await storage.saveProject(projA);
      await storage.saveProject(projB);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: projA.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: projA.id,
              name: projA.name,
              updatedAt: projA.updatedAt,
              nodeCount: projA.nodes.length,
            ),
            ProjectSummary(
              id: projB.id,
              name: projB.name,
              updatedAt: projB.updatedAt,
              nodeCount: projB.nodes.length,
            ),
          ],
        ),
      );

      final ctrl = MindMapController(storage: storage, persistAppearance: false);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      Widget buildHub() {
        final theme = AetherThemeData(brightness: Brightness.light);
        return MaterialApp(
          theme: theme.toThemeData(),
          builder: (_, child) => AetherTheme(
            data: theme,
            child: child ?? const SizedBox.shrink(),
          ),
          home: AetherOverlayHost(
            child: DeliverablesHubPage(
              controller: ctrl,
              onOpenAiSettings: () {},
            ),
          ),
        );
      }

      await tester.pumpWidget(buildHub());
      await tester.pumpAndSettle();

      // 默认仅勾选核心交付物
      expect(find.text('早期核心架构里程碑'), findsOneWidget);
      expect(find.text('完成索引压缩优化'), findsNothing);
      expect(find.text('自动生成压测基准'), findsNothing);

      // 打开「已完成任务」与「Agent 成果」分类开关
      await tester.tap(find.byKey(const ValueKey('deliverables_cat_completed')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('deliverables_cat_agent')));
      await tester.pumpAndSettle();
      expect(find.text('完成索引压缩优化'), findsOneWidget);
      expect(find.text('自动生成压测基准'), findsOneWidget);

      // 切换「本周」筛选：保留本周完成的任务，排除两个月前的旧交付物
      await tester.tap(find.byKey(const ValueKey('deliverables_range_this_week')));
      await tester.pumpAndSettle();
      expect(find.text('完成索引压缩优化'), findsOneWidget);
      expect(find.text('早期核心架构里程碑'), findsNothing);

      // 点击「离线导出 Markdown」自动保存到历史记录
      await tester.tap(find.byKey(const ValueKey('export_offline_digest_btn')));
      await tester.pumpAndSettle();
      expect(clipboardCalls.last, contains('完成索引压缩优化'));
      expect(storage.reports.length, 1);

      // 模拟关闭并重新打开 DeliverablesHubPage
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildHub());
      await tester.pumpAndSettle();

      // 切到「历史 (1)」标签，验证已保存报告可重新查看、复制与删除
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('deliverables_studio_mode_switcher')),
          matching: find.text('历史 (1)'),
        ),
      );
      await tester.pumpAndSettle();

      final savedId = storage.reports.keys.single;
      final reportCard = find.byKey(ValueKey('saved_report_card_$savedId'));
      expect(reportCard, findsOneWidget);

      // 点击卡片重新打开预览
      await tester.tap(reportCard);
      await tester.pumpAndSettle();
      expect(find.textContaining('完成索引压缩优化'), findsWidgets);

      // 再切回历史并删除该报告
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('deliverables_studio_mode_switcher')),
          matching: find.text('历史 (1)'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('delete_saved_report_$savedId')));
      await tester.pumpAndSettle();
      expect(storage.reports, isEmpty);
      expect(find.text('暂无历史报告'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
