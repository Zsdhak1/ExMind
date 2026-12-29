import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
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

Color _parseHex(String hex) {
  final cleaned = hex.trim().replaceAll('#', '');
  return Color(int.parse('FF$cleaned', radix: 16));
}

void main() {
  group('WCAG 2.2 AA contrast compliance', () {
    testWidgets(
      'collapsed branch badge in MindMapCanvas adapts text ink to >= 4.5:1 across light and dark branch fills',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
        await tester.pumpAndSettle();

        final ctrl =
            tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;
        final project = ctrl.activeProject!;
        final stage1Id = project.nodes.values
            .firstWhere(
              (n) => n.id != project.rootNodeId && n.childrenIds.isNotEmpty,
            )
            .id;

        ctrl.toggleCollapse(stage1Id);
        await tester.pumpAndSettle();

        final badgeFinder = find.byKey(ValueKey('collapse_btn_$stage1Id'));
        expect(badgeFinder, findsOneWidget);

        ({Color bg, Color fg}) readRenderedBadgeColors() {
          final container = tester.widget<Container>(
            find.descendant(of: badgeFinder, matching: find.byType(Container)),
          );
          final decoration = container.decoration! as BoxDecoration;
          final text = tester.widget<Text>(
            find.descendant(of: badgeFinder, matching: find.byType(Text)),
          );
          return (bg: decoration.color!, fg: text.style!.color!);
        }

        // 1. Dawn scheme (light coral branch fill where white text fails 4.5:1)
        ctrl.updateCanvasStyle(
          (cs) => cs.copyWith(rainbowBranch: false, colorSchemeId: 'dawn'),
        );
        await tester.pumpAndSettle();
        final dawn = readRenderedBadgeColors();
        expect(
          AetherColorMath.contrastRatio(Colors.white, dawn.bg),
          lessThan(4.5),
          reason: 'Dawn branch fill should fail with hardcoded white text',
        );
        expect(dawn.fg, isNot(Colors.white));
        expect(
          AetherColorMath.contrastRatio(dawn.fg, dawn.bg),
          greaterThanOrEqualTo(4.5),
          reason: 'Dawn collapse badge text must meet >= 4.5:1',
        );

        // 2. Pastel rainbow palette (light sky blue branch fill)
        ctrl.updateCanvasStyle(
          (cs) => cs.copyWith(rainbowBranch: true, rainbowPaletteId: 'pastel'),
        );
        await tester.pumpAndSettle();
        final pastel = readRenderedBadgeColors();
        expect(
          AetherColorMath.contrastRatio(Colors.white, pastel.bg),
          lessThan(4.5),
          reason: 'Pastel branch fill should fail with hardcoded white text',
        );
        expect(pastel.fg, isNot(Colors.white));
        expect(
          AetherColorMath.contrastRatio(pastel.fg, pastel.bg),
          greaterThanOrEqualTo(4.5),
          reason: 'Pastel collapse badge text must meet >= 4.5:1',
        );

        // 3. Rose scheme (dark rose branch fill where white text already passes)
        ctrl.updateCanvasStyle(
          (cs) => cs.copyWith(rainbowBranch: false, colorSchemeId: 'rose'),
        );
        await tester.pumpAndSettle();
        final rose = readRenderedBadgeColors();
        expect(
          AetherColorMath.contrastRatio(rose.fg, rose.bg),
          greaterThanOrEqualTo(4.5),
          reason: 'Rose collapse badge text must meet >= 4.5:1',
        );
      },
    );

    testWidgets(
      'completed task NodeCard keeps strikethrough and >= 4.5:1 contrast in light and dark modes',
      (tester) async {
        final node = MindNode(
          id: 'task_done_1',
          title: 'Completed task title',
          isTask: true,
          isDone: true,
        );
        const canvasStyle = CanvasStyle();

        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final aetherData = AppTheme.aetherData(brightness: brightness);
          final surfaceBase = isDark ? const Color(0xFF1A2230) : Colors.white;
          final accent = AppTheme.defaultSeed;
          final expectedBg = Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.2 : 0.095),
            surfaceBase,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.enhanceMaterialTheme(aetherData.toThemeData()),
              builder: (context, child) => AetherTheme(
                data: aetherData,
                child: AetherOverlayHost(child: child!),
              ),
              home: Scaffold(
                body: Center(
                  child: NodeCard(
                    node: node,
                    depth: 1,
                    accentColor: accent,
                    canvasStyle: canvasStyle,
                    progress: const TaskProgress(done: 1, total: 1),
                    hiddenDescendantCount: 0,
                    isSelected: false,
                    isEditing: false,
                    isDimmed: false,
                    isBeingDragged: false,
                    onTap: () {},
                    onDoubleTap: () {},
                    onToggleDone: () {},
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
            ),
          );

          final textWidget = tester.widget<Text>(
            find.text('Completed task title'),
          );
          final style = textWidget.style!;
          expect(style.decoration, TextDecoration.lineThrough);
          expect(style.color, isNotNull);
          expect(
            AetherColorMath.contrastRatio(style.color!, expectedBg),
            greaterThanOrEqualTo(4.5),
            reason: 'Completed task contrast in ${brightness.name} mode',
          );
        }
      },
    );

    testWidgets(
      'completed underline NodeCard adapts contrast to custom dark canvas background under light theme',
      (tester) async {
        final node = MindNode(
          id: 'task_done_underline',
          title: 'Completed underline task',
          isTask: true,
          isDone: true,
          style: NodeStyle(shape: NodeShape.underline),
        );
        const canvasBgHex = '#121316';
        final canvasBg = _parseHex(canvasBgHex);
        const canvasStyle = CanvasStyle(backgroundColorHex: canvasBgHex);
        final aetherData = AppTheme.aetherData(brightness: Brightness.light);
        final accent = AppTheme.defaultSeed;

        for (final isSelected in <bool>[false, true]) {
          final expectedBg = isSelected
              ? Color.alphaBlend(accent.withValues(alpha: 0.08), canvasBg)
              : canvasBg;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.enhanceMaterialTheme(aetherData.toThemeData()),
              builder: (context, child) => AetherTheme(
                data: aetherData,
                child: AetherOverlayHost(child: child!),
              ),
              home: Scaffold(
                body: Center(
                  child: NodeCard(
                    node: node,
                    depth: 2,
                    accentColor: accent,
                    canvasStyle: canvasStyle,
                    progress: const TaskProgress(done: 1, total: 1),
                    hiddenDescendantCount: 0,
                    isSelected: isSelected,
                    isEditing: false,
                    isDimmed: false,
                    isBeingDragged: false,
                    onTap: () {},
                    onDoubleTap: () {},
                    onToggleDone: () {},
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
            ),
          );

          final textWidget = tester.widget<Text>(
            find.text('Completed underline task'),
          );
          final style = textWidget.style!;
          expect(style.decoration, TextDecoration.lineThrough);
          expect(style.color, isNotNull);
          expect(
            AetherColorMath.contrastRatio(style.color!, expectedBg),
            greaterThanOrEqualTo(4.5),
            reason:
                'Underline completed task contrast (isSelected=$isSelected) on $canvasBgHex',
          );
        }
      },
    );

    test(
      'web/index.html splash --tide-pct meets >= 4.5:1 while keeping semi-transparent --tide-track',
      () {
        final html = File('web/index.html').readAsStringSync();
        final rootBlock = RegExp(
          r':root\s*\{([^}]*)\}',
          dotAll: true,
        ).firstMatch(html)!.group(1)!;
        final darkBlock = RegExp(
          r':root\[data-theme="dark"\]\s*\{([^}]*)\}',
          dotAll: true,
        ).firstMatch(html)!.group(1)!;

        String token(String block, String name) =>
            RegExp('$name:\\s*([^;]+);').firstMatch(block)!.group(1)!.trim();

        final lightSurface = _parseHex(token(rootBlock, '--tide-surface'));
        final lightPct = _parseHex(token(rootBlock, '--tide-pct'));
        expect(
          AetherColorMath.contrastRatio(lightPct, lightSurface),
          greaterThanOrEqualTo(4.5),
        );
        expect(token(rootBlock, '--tide-track'), startsWith('rgba('));

        final darkSurface = _parseHex(token(darkBlock, '--tide-surface'));
        final darkPct = _parseHex(token(darkBlock, '--tide-pct'));
        expect(
          AetherColorMath.contrastRatio(darkPct, darkSurface),
          greaterThanOrEqualTo(4.5),
        );
        expect(token(darkBlock, '--tide-track'), startsWith('rgba('));
      },
    );
  });
}
