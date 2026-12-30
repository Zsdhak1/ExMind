import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/theme/node_contrast.dart';
import 'package:exmind/theme/node_palette.dart';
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

    test(
      'NodeContrast.resolveOnColor meets >= 4.5:1 for all 50 colorGrid50, 28 rainbowPalettes, and 50 colorSchemes solid fills',
      () {
        // 50 colorGrid50 swatches
        expect(NodePalette.colorGrid50.length, 50);
        for (final hex in NodePalette.colorGrid50) {
          final bg = _parseHex(hex);
          final ink = NodeContrast.resolveOnColor(bg);
          final ratio = AetherColorMath.contrastRatio(ink, bg);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: 'colorGrid50 $hex primary ink contrast was $ratio',
          );
          final muted = NodeContrast.resolveMutedInk(ink, bg, alpha: 0.85);
          final mutedRatio = AetherColorMath.contrastRatio(muted, bg);
          expect(
            mutedRatio,
            greaterThanOrEqualTo(4.5),
            reason: 'colorGrid50 $hex muted ink contrast was $mutedRatio',
          );
        }

        // 28 rainbowPalettes colors
        var rainbowCount = 0;
        for (final palette in NodePalette.rainbowPalettes) {
          for (final bg in palette.colors) {
            rainbowCount++;
            final ink = NodeContrast.resolveOnColor(bg);
            final ratio = AetherColorMath.contrastRatio(ink, bg);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason:
                  'rainbowPalette ${palette.id} #${bg.toARGB32().toRadixString(16)} contrast was $ratio',
            );
          }
        }
        expect(rainbowCount, 28);

        // 50 colorSchemes branch colors
        var schemeBranchCount = 0;
        for (final scheme in NodePalette.colorSchemes) {
          for (final bg in scheme.branchColors) {
            schemeBranchCount++;
            final ink = NodeContrast.resolveOnColor(bg);
            final ratio = AetherColorMath.contrastRatio(ink, bg);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason:
                  'colorScheme ${scheme.id} #${bg.toARGB32().toRadixString(16)} contrast was $ratio',
            );
          }
        }
        expect(schemeBranchCount, 50);

        // Spot-check bright and mid-tone presets explicitly mentioned in spec
        for (final hex in const <String>[
          '#FBBF24',
          '#0284C7',
          '#8B5CF6',
          '#3B6EF5',
          '#6366F1',
          '#C85A48',
          '#5D7FA3',
        ]) {
          final bg = _parseHex(hex);
          final ink = NodeContrast.resolveOnColor(bg);
          expect(
            AetherColorMath.contrastRatio(ink, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'Preset $hex must meet >= 4.5:1',
          );
        }
      },
    );

    testWidgets(
      'MarkdownNodeContent renders dark links, bullets, and muted text on light solid fills and white accents on dark solid fills',
      (tester) async {
        const mdSource = '- Bullet with [Link](https://example.com) and `code`\n> Quoted muted note';

        Widget wrapNodeCard(MindNode node, Brightness brightness) {
          final aetherData = AppTheme.aetherData(brightness: brightness);
          return MaterialApp(
            theme: AppTheme.enhanceMaterialTheme(aetherData.toThemeData()),
            builder: (context, child) => AetherTheme(
              data: aetherData,
              child: AetherOverlayHost(child: child!),
            ),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 320,
                  child: NodeCard(
                    node: node,
                    depth: 1,
                    accentColor: AppTheme.defaultSeed,
                    canvasStyle: const CanvasStyle(),
                    progress: const TaskProgress(done: 0, total: 0),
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
        }

        Color? findSpanColor(WidgetTester tester, String targetText) {
          for (final text in tester.widgetList<Text>(find.byType(Text))) {
            if (text.data == targetText) {
              return text.style?.color;
            }
            final span = text.textSpan;
            if (span is TextSpan) {
              Color? walk(TextSpan s, Color? inherited) {
                final cur = s.style?.color ?? inherited;
                if (s.text == targetText) return cur;
                for (final child in s.children ?? const <InlineSpan>[]) {
                  if (child is TextSpan) {
                    final found = walk(child, cur);
                    if (found != null) return found;
                  }
                }
                return null;
              }

              final found = walk(span, span.style?.color);
              if (found != null) return found;
            }
          }
          return null;
        }

        for (final brightness in Brightness.values) {
          // Light solid fills: #FFFFFF and #FDE68A must render dark accents
          for (final hex in const <String>['#FFFFFF', '#FDE68A', '#FBBF24']) {
            final bg = _parseHex(hex);
            final node = MindNode(
              id: 'md_light_${hex}_${brightness.name}',
              title: mdSource,
              style: NodeStyle(
                fillMode: NodeFillMode.solid,
                fillColorHex: hex,
              ),
            );
            await tester.pumpWidget(wrapNodeCard(node, brightness));

            final bulletColor = findSpanColor(tester, '•')!;
            final linkColor = findSpanColor(tester, 'Link')!;
            final mutedColor = findSpanColor(tester, 'Quoted muted note')!;

            expect(
              bulletColor.computeLuminance(),
              lessThan(0.2),
              reason: 'Bullet on light solid $hex (${brightness.name}) must be dark',
            );
            expect(
              linkColor.computeLuminance(),
              lessThan(0.2),
              reason: 'Link on light solid $hex (${brightness.name}) must be dark',
            );
            expect(
              mutedColor.computeLuminance(),
              lessThan(0.2),
              reason: 'Muted text on light solid $hex (${brightness.name}) must be dark',
            );
            expect(
              AetherColorMath.contrastRatio(bulletColor, bg),
              greaterThanOrEqualTo(4.5),
            );
            expect(
              AetherColorMath.contrastRatio(linkColor, bg),
              greaterThanOrEqualTo(4.5),
            );
            expect(
              AetherColorMath.contrastRatio(mutedColor, bg),
              greaterThanOrEqualTo(4.5),
            );
          }

          // Dark solid fill: #111827 must render light/white accents
          final darkBg = _parseHex('#111827');
          final darkNode = MindNode(
            id: 'md_dark_${brightness.name}',
            title: mdSource,
            style: const NodeStyle(
              fillMode: NodeFillMode.solid,
              fillColorHex: '#111827',
            ),
          );
          await tester.pumpWidget(wrapNodeCard(darkNode, brightness));

          final bulletColor = findSpanColor(tester, '•')!;
          final linkColor = findSpanColor(tester, 'Link')!;
          final mutedColor = findSpanColor(tester, 'Quoted muted note')!;

          expect(bulletColor, Colors.white);
          expect(linkColor, Colors.white);
          expect(
            AetherColorMath.contrastRatio(mutedColor, darkBg),
            greaterThanOrEqualTo(4.5),
          );
        }

        // Verify all 50 colorGrid50 solid fills pass >= 4.5:1 for links, bullets, and muted text
        final lightData = AppTheme.aetherData(brightness: Brightness.light);
        for (final hex in NodePalette.colorGrid50) {
          final bg = _parseHex(hex);
          final ink = NodeContrast.resolveOnColor(bg);
          final isDarkFill = NodeContrast.isDarkFill(
            resolvedInk: ink,
            background: bg,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.enhanceMaterialTheme(lightData.toThemeData()),
              builder: (context, child) => AetherTheme(
                data: lightData,
                child: AetherOverlayHost(child: child!),
              ),
              home: Scaffold(
                body: MarkdownNodeContent(
                  source: mdSource,
                  baseStyle: TextStyle(fontSize: 13.5, color: ink),
                  accentColor: ink,
                  isInverted: true,
                  surfaceColor: bg,
                  isDarkFill: isDarkFill,
                ),
              ),
            ),
          );

          final bulletColor = findSpanColor(tester, '•')!;
          final linkColor = findSpanColor(tester, 'Link')!;
          final mutedColor = findSpanColor(tester, 'Quoted muted note')!;

          expect(
            AetherColorMath.contrastRatio(bulletColor, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'colorGrid50 $hex bullet contrast failed',
          );
          expect(
            AetherColorMath.contrastRatio(linkColor, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'colorGrid50 $hex link contrast failed',
          );
          expect(
            AetherColorMath.contrastRatio(mutedColor, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'colorGrid50 $hex muted contrast failed',
          );
        }
      },
    );

    testWidgets(
      'ChecklistNodeBody and _TaskCheckbox render checkmarks with >= 4.5:1 contrast in light and dark themes on light and dark solid nodes',
      (tester) async {
        for (final brightness in Brightness.values) {
          final aetherData = AppTheme.aetherData(brightness: brightness);
          for (final hex in const <String>['#FFFFFF', '#FDE68A', '#FBBF24', '#111827']) {
            final fillBg = _parseHex(hex);

            // 1. ChecklistNodeBody inside solid NodeCard
            final checklistNode = MindNode(
              id: 'chk_node_${hex}_${brightness.name}',
              title: 'Checklist Card',
              kind: NodeKind.checklist,
              style: NodeStyle(
                fillMode: NodeFillMode.solid,
                fillColorHex: hex,
              ),
              payload: NodePayload(
                checklistItems: <NodeChecklistItem>[
                  NodeChecklistItem(id: 'i1', text: 'Done item', isDone: true),
                  NodeChecklistItem(id: 'i2', text: 'Open item', isDone: false),
                ],
              ),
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
                    child: SizedBox(
                      width: 280,
                      height: 160,
                      child: NodeCard(
                        node: checklistNode,
                        depth: 1,
                        accentColor: AppTheme.defaultSeed,
                        canvasStyle: const CanvasStyle(),
                        progress: const TaskProgress(done: 1, total: 2),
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
              ),
            );

            final chkRow = find.byKey(ValueKey('chk_${checklistNode.id}_i1'));
            final chkBox = tester.widget<Container>(
              find.descendant(of: chkRow, matching: find.byType(Container)).first,
            );
            final boxFill = (chkBox.decoration! as BoxDecoration).color!;
            final chkIcon = tester.widget<AetherIcon>(
              find.descendant(of: chkRow, matching: find.byType(AetherIcon)),
            );

            expect(
              AetherColorMath.contrastRatio(boxFill, fillBg),
              greaterThanOrEqualTo(3.0),
              reason: 'Checklist box fill graphical contrast on $hex (${brightness.name})',
            );
            expect(
              AetherColorMath.contrastRatio(chkIcon.color!, boxFill),
              greaterThanOrEqualTo(4.5),
              reason: 'Checklist checkmark contrast on $hex (${brightness.name})',
            );

            // 2. _TaskCheckbox inside solid NodeCard
            final taskNode = MindNode(
              id: 'task_solid_${hex}_${brightness.name}',
              title: 'Solid task',
              isTask: true,
              isDone: true,
              style: NodeStyle(
                fillMode: NodeFillMode.solid,
                fillColorHex: hex,
              ),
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
                      node: taskNode,
                      depth: 1,
                      accentColor: AppTheme.defaultSeed,
                      canvasStyle: const CanvasStyle(),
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

            final animBox = tester.widget<AnimatedContainer>(
              find.byType(AnimatedContainer).first,
            );
            final taskBoxFill = (animBox.decoration! as BoxDecoration).color!;
            final taskCheckIcon = tester.widget<AetherIcon>(
              find.descendant(
                of: find.byType(AnimatedContainer).first,
                matching: find.byType(AetherIcon),
              ),
            );

            expect(
              AetherColorMath.contrastRatio(taskBoxFill, fillBg),
              greaterThanOrEqualTo(3.0),
              reason: '_TaskCheckbox box graphical contrast on $hex (${brightness.name})',
            );
            expect(
              AetherColorMath.contrastRatio(taskCheckIcon.color!, taskBoxFill),
              greaterThanOrEqualTo(4.5),
              reason: '_TaskCheckbox checkmark contrast on $hex (${brightness.name})',
            );
          }
        }
      },
    );

    testWidgets(
      'custom textColorHex overrides, underline nodes over custom canvas backgrounds, and inline notes meet >= 4.5:1 contrast',
      (tester) async {
        Future<void> pumpCard(
          MindNode node, {
          CanvasStyle canvasStyle = const CanvasStyle(),
          Brightness brightness = Brightness.light,
        }) async {
          final aetherData = AppTheme.aetherData(brightness: brightness);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.enhanceMaterialTheme(aetherData.toThemeData()),
              builder: (context, child) => AetherTheme(
                data: aetherData,
                child: AetherOverlayHost(child: child!),
              ),
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 300,
                    child: NodeCard(
                      node: node,
                      depth: 2,
                      accentColor: AppTheme.defaultSeed,
                      canvasStyle: canvasStyle,
                      progress: const TaskProgress(done: 0, total: 0),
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
            ),
          );
        }

        // 1. Low-contrast custom textColorHex on light solid fill (#FFFFFF with #FDE68A text)
        await pumpCard(
          MindNode(
            id: 'custom_text_1',
            title: 'Guarded custom text',
            style: const NodeStyle(
              fillMode: NodeFillMode.solid,
              fillColorHex: '#FFFFFF',
              textColorHex: '#FDE68A',
            ),
          ),
        );
        final guardedColor1 =
            tester.widget<Text>(find.text('Guarded custom text')).style!.color!;
        expect(
          AetherColorMath.contrastRatio(guardedColor1, _parseHex('#FFFFFF')),
          greaterThanOrEqualTo(4.5),
        );

        // 2. Low-contrast custom textColorHex on dark solid fill (#111827 with #1F2937 text)
        await pumpCard(
          MindNode(
            id: 'custom_text_2',
            title: 'Guarded dark custom text',
            style: const NodeStyle(
              fillMode: NodeFillMode.solid,
              fillColorHex: '#111827',
              textColorHex: '#1F2937',
            ),
          ),
        );
        final guardedColor2 = tester
            .widget<Text>(find.text('Guarded dark custom text'))
            .style!
            .color!;
        expect(
          AetherColorMath.contrastRatio(guardedColor2, _parseHex('#111827')),
          greaterThanOrEqualTo(4.5),
        );

        // 3. Undone underline node over custom dark canvas background in light mode
        const darkCanvasHex = '#121316';
        await pumpCard(
          MindNode(
            id: 'underline_dark_bg',
            title: 'Underline on dark canvas',
            style: const NodeStyle(shape: NodeShape.underline),
          ),
          canvasStyle: const CanvasStyle(backgroundColorHex: darkCanvasHex),
          brightness: Brightness.light,
        );
        final underlineDarkColor = tester
            .widget<Text>(find.text('Underline on dark canvas'))
            .style!
            .color!;
        expect(
          AetherColorMath.contrastRatio(
            underlineDarkColor,
            _parseHex(darkCanvasHex),
          ),
          greaterThanOrEqualTo(4.5),
        );

        // 4. Undone underline node over custom light canvas background in dark mode
        const lightCanvasHex = '#FFFFFF';
        await pumpCard(
          MindNode(
            id: 'underline_light_bg',
            title: 'Underline on light canvas',
            style: const NodeStyle(shape: NodeShape.underline),
          ),
          canvasStyle: const CanvasStyle(backgroundColorHex: lightCanvasHex),
          brightness: Brightness.dark,
        );
        final underlineLightColor = tester
            .widget<Text>(find.text('Underline on light canvas'))
            .style!
            .color!;
        expect(
          AetherColorMath.contrastRatio(
            underlineLightColor,
            _parseHex(lightCanvasHex),
          ),
          greaterThanOrEqualTo(4.5),
        );

        // 5. Inline note text contrast composited against overlay on solid fills
        for (final hex in const <String>[
          '#FFFFFF',
          '#FBBF24',
          '#0284C7',
          '#111827',
        ]) {
          final fillBg = _parseHex(hex);
          final node = MindNode(
            id: 'inline_note_$hex',
            title: 'Title $hex',
            note: 'Inline note body',
            isNoteExpanded: true,
            style: NodeStyle(
              fillMode: NodeFillMode.solid,
              fillColorHex: hex,
            ),
          );
          await pumpCard(node);

          final noteContainer = tester.widget<Container>(
            find.byKey(ValueKey('node_inline_note_${node.id}')),
          );
          final overlay = (noteContainer.decoration! as BoxDecoration).color!;
          final effectiveNoteBg = AetherColorMath.composite(overlay, fillBg);
          final noteText = tester.widget<Text>(find.text('Inline note body'));
          expect(
            AetherColorMath.contrastRatio(noteText.style!.color!, effectiveNoteBg),
            greaterThanOrEqualTo(4.5),
            reason: 'Inline note text on solid $hex must meet >= 4.5:1',
          );
        }
      },
    );
  });
}
