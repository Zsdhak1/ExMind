import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/rich_node_body.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/media_preview_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/theme/contrast_colors.dart';
import 'package:exmind/theme/node_palette.dart';
import 'package:exmind/ui/inspector_details_tab.dart';
import 'package:exmind/ui/inspector_shared.dart';
import 'package:exmind/ui/left_global_sidebar.dart';
import 'package:exmind/ui/node_gallery_preview.dart';
import 'package:exmind/ui/project_todo_floating_sidebar.dart';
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

    const harnessStatuses = <String>[
      'running',
      'waiting',
      'error',
      'done',
      'idle',
    ];

    const fileBadgeSamples = <({String category, String fileName})>[
      (category: 'pdf', fileName: 'spec.pdf'),
      (category: 'ppt', fileName: 'deck.pptx'),
      (category: 'doc', fileName: 'brief.docx'),
      (category: 'sheet', fileName: 'metrics.xlsx'),
      (category: 'image', fileName: 'diagram.png'),
      (category: 'text', fileName: 'notes.md'),
      (category: 'archive', fileName: 'bundle.zip'),
      (category: 'other', fileName: 'payload.bin'),
    ];

    const annotationPresetHexes = <String>[
      '#3B6EF5',
      '#059669',
      '#D97706',
      '#DC2626',
      '#7C3AED',
      '#64748B',
    ];

    Widget wrapWithTheme(Brightness brightness, Widget child) {
      final aetherData = AppTheme.aetherData(brightness: brightness);
      return MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(aetherData.toThemeData()),
        builder: (context, inner) => AetherTheme(
          data: aetherData,
          child: AetherOverlayHost(child: inner!),
        ),
        home: Scaffold(body: child),
      );
    }

    test(
      'ExMindContrast.harnessStatusBadge passes >= 4.5:1 for all 5 statuses in light and dark themes',
      () {
        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final colors = AppTheme.aetherData(brightness: brightness).colors;
          final surfaces = <Color>[
            colors.surface,
            isDark ? colors.surfaceContainer : colors.surface,
          ];
          for (final surface in surfaces) {
            for (final status in harnessStatuses) {
              final badge = ExMindContrast.harnessStatusBadge(
                status,
                colors: colors,
                brightness: brightness,
                surface: surface,
              );
              final ratio = AetherColorMath.contrastRatio(
                badge.fg,
                badge.effectiveBg,
              );
              expect(
                ratio,
                greaterThanOrEqualTo(4.5),
                reason:
                    'Harness status "$status" in ${brightness.name} mode (ratio=${ratio.toStringAsFixed(2)})',
              );
            }
          }
        }
      },
    );

    test(
      'ExMindContrast.fileTypeBadge passes >= 4.5:1 for all 8 categories across inspector, gallery, and canvas surfaces while preserving distinct hues',
      () {
        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final colors = AppTheme.aetherData(brightness: brightness).colors;
          final surfaceConfigs = <({String label, Color surface, double alpha})>[
            (
              label: 'inspector',
              surface: isDark ? colors.surfaceContainer : colors.surface,
              alpha: 0.14,
            ),
            (
              label: 'gallery',
              surface: Color.alphaBlend(
                AppTheme.defaultSeed.withValues(alpha: isDark ? 0.08 : 0.045),
                isDark ? colors.surfaceContainerHigh : colors.surface,
              ),
              alpha: isDark ? 0.22 : 0.14,
            ),
            (
              label: 'canvas',
              surface: isDark ? const Color(0xFF1A2230) : colors.surface,
              alpha: 0.14,
            ),
          ];

          for (final cfg in surfaceConfigs) {
            final resolvedByCategory = <String, Color>{};
            for (final sample in fileBadgeSamples) {
              final info = describeFileType(sample.fileName);
              expect(info.category, sample.category);
              final badge = ExMindContrast.fileTypeBadge(
                info,
                surface: cfg.surface,
                fillAlpha: cfg.alpha,
              );
              final ratio = AetherColorMath.contrastRatio(
                badge.fg,
                badge.effectiveBg,
              );
              expect(
                ratio,
                greaterThanOrEqualTo(4.5),
                reason:
                    'File badge "${sample.category}" on ${cfg.label} in ${brightness.name} mode (ratio=${ratio.toStringAsFixed(2)})',
              );
              resolvedByCategory[sample.category] = badge.fg;
            }
            // All 6 chromatic categories must keep distinct foreground colors.
            final chromatic = <Color>{
              resolvedByCategory['pdf']!,
              resolvedByCategory['ppt']!,
              resolvedByCategory['doc']!,
              resolvedByCategory['sheet']!,
              resolvedByCategory['image']!,
              resolvedByCategory['text']!,
            };
            expect(
              chromatic.length,
              6,
              reason:
                  'Chromatic file badge hues must remain distinct on ${cfg.label} (${brightness.name})',
            );
          }
        }
      },
    );

    test(
      'ExMindContrast annotation presets pass >= 4.5:1 for all 6 boundary and 6 relationship pills in light and dark themes',
      () {
        final palette = NodePalette.schemeById(const CanvasStyle().colorSchemeId);
        for (final hex in annotationPresetHexes) {
          final color = _parseHex(hex);
          // Boundary pill on solid fill
          final boundaryFg = ExMindContrast.onSolid(color);
          expect(
            AetherColorMath.contrastRatio(boundaryFg, color),
            greaterThanOrEqualTo(4.5),
            reason: 'Boundary preset $hex must meet >= 4.5:1',
          );

          // Relationship pill on light and dark composited fills
          for (final brightness in Brightness.values) {
            final isDark = brightness == Brightness.dark;
            final canvasBg =
                isDark ? palette.canvasBgDark : palette.canvasBgLight;
            final pillFill = isDark
                ? const Color(0xFF1F2430).withValues(alpha: 0.94)
                : Colors.white.withValues(alpha: 0.96);
            final effectiveBg = AetherColorMath.composite(pillFill, canvasBg);
            final relFg = ExMindContrast.onBackdrop(
              color,
              canvasBg,
              fill: pillFill,
            );
            expect(
              AetherColorMath.contrastRatio(relFg, effectiveBg),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Relationship preset $hex in ${brightness.name} mode must meet >= 4.5:1',
            );
          }
        }
      },
    );

    test(
      'ExMindContrast.mutedText passes >= 4.5:1 in light and dark themes while staying distinct from primary text',
      () {
        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final colors = AppTheme.aetherData(brightness: brightness).colors;
          final surfaces = <Color>[
            isDark ? colors.surfaceContainer : colors.surface,
            isDark
                ? colors.surfaceContainerLow
                : colors.surfaceContainerLowest,
          ];
          for (final surface in surfaces) {
            final muted = ExMindContrast.mutedText(
              base: colors.onSurfaceVariant,
              surface: surface,
            );
            expect(muted.a, 1.0);
            expect(muted, isNot(colors.onSurface));
            expect(
              AetherColorMath.contrastRatio(muted, surface),
              greaterThanOrEqualTo(4.5),
              reason: 'mutedText in ${brightness.name} mode must meet >= 4.5:1',
            );
          }
        }
      },
    );

    testWidgets(
      'LeftGlobalSidebar harness status pills render >= 4.5:1 across all 5 statuses in light and dark themes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final storage = _MemStorage();
        final ctrl = MindMapController(
          storage: storage,
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await ctrl.initialize();
        addTearDown(ctrl.dispose);
        final project = ctrl.activeProject!;
        final statusLabels = <String, String>{
          'running': '运行中',
          'waiting': '待确认',
          'error': '异常',
          'done': '已完成',
          'idle': '空闲',
        };
        for (final status in harnessStatuses) {
          final nodeId = ctrl.addChildNode(project.rootNodeId, startEdit: false)!;
          ctrl.bindHarnessSession(
            nodeId: nodeId,
            harnessName: 'Agent-$status',
            sessionId: 'sess_$status',
            sessionTitle: 'Session $status',
            status: status,
          );
        }

        for (final brightness in Brightness.values) {
          final colors = AppTheme.aetherData(brightness: brightness).colors;
          await tester.pumpWidget(
            wrapWithTheme(
              brightness,
              SizedBox(
                width: 300,
                height: 1600,
                child: LeftGlobalSidebar(
                  controller: ctrl,
                  tabIndex: 1,
                  onTabChanged: (_) {},
                  onClose: () {},
                  onFocusNode: (_) {},
                  onStartEditNode: (_) {},
                  onOpenNodeDetails: (_) {},
                  onJumpBackHarness: (_) {},
                  onOpenMcpSettings: () {},
                  onOpenDeliverablesHub: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final entry in statusLabels.entries) {
            final textFinder = find.descendant(
              of: find.byType(AetherCard),
              matching: find.text(entry.value),
            );
            expect(
              textFinder,
              findsOneWidget,
              reason: 'Expected pill "${entry.value}" (${entry.key})',
            );
            final textWidget = tester.widget<Text>(textFinder);
            final container = tester.widget<Container>(
              find
                  .ancestor(of: textFinder, matching: find.byType(Container))
                  .first,
            );
            final fill = (container.decoration! as BoxDecoration).color!;
            final effectiveBg = AetherColorMath.composite(fill, colors.surface);
            expect(
              AetherColorMath.contrastRatio(textWidget.style!.color!, effectiveBg),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Rendered LeftGlobalSidebar pill "${entry.key}" in ${brightness.name}',
            );
          }
        }
      },
    );

    testWidgets(
      'File-type badges in InspectorDetailsTab, MiniNodeCardPreview, and FileNodeBody render >= 4.5:1 in light and dark themes',
      (tester) async {
        final storage = _MemStorage();
        final ctrl = MindMapController(
          storage: storage,
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await ctrl.initialize();
        addTearDown(ctrl.dispose);

        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final colors = AppTheme.aetherData(brightness: brightness).colors;
          final inspectorSurface =
              isDark ? colors.surfaceContainer : colors.surface;
          final gallerySurface = Color.alphaBlend(
            AppTheme.defaultSeed.withValues(alpha: isDark ? 0.08 : 0.045),
            isDark ? colors.surfaceContainerHigh : colors.surface,
          );
          final canvasSurface =
              isDark ? const Color(0xFF1A2230) : colors.surface;

          for (final sample in fileBadgeSamples) {
            final info = describeFileType(sample.fileName);
            final fileNode = MindNode(
              id: 'file_${sample.category}',
              title: sample.fileName,
              kind: NodeKind.file,
              payload: NodePayload(
                fileRef: AttachmentRef(
                  id: 'att_${sample.category}',
                  name: sample.fileName,
                ),
                fileDisplayMode: FileNodeDisplayMode.badgeCard,
              ),
            );

            // 1. MiniNodeCardPreview (gallery)
            await tester.pumpWidget(
              wrapWithTheme(
                brightness,
                Center(
                  child: MiniNodeCardPreview(
                    node: fileNode,
                    accentColor: AppTheme.defaultSeed,
                  ),
                ),
              ),
            );
            final galleryTextFinder = find.text(info.shortLabel);
            final galleryText = tester.widget<Text>(galleryTextFinder);
            final galleryBox = tester.widget<Container>(
              find
                  .ancestor(
                    of: galleryTextFinder,
                    matching: find.byType(Container),
                  )
                  .first,
            );
            final galleryBg = AetherColorMath.composite(
              (galleryBox.decoration! as BoxDecoration).color!,
              gallerySurface,
            );
            expect(
              AetherColorMath.contrastRatio(galleryText.style!.color!, galleryBg),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Gallery badge ${sample.category} in ${brightness.name}',
            );

            // 2. FileNodeBody (canvas)
            await tester.pumpWidget(
              wrapWithTheme(
                brightness,
                Center(
                  child: SizedBox(
                    width: 240,
                    height: 64,
                    child: FileNodeBody(
                      node: fileNode,
                      accentColor: AppTheme.defaultSeed,
                      textColor: colors.onSurface,
                      isInverted: false,
                      onToggleContentCollapsed: () {},
                      onToggleDisplayMode: (_) {},
                      onChangePage: (_, {pageCount, aspectRatio}) {},
                      onOpenFile: () {},
                      onOpenLightbox: () {},
                      onRelocateMedia: () {},
                    ),
                  ),
                ),
              ),
            );
            final canvasTextFinder = find.text(info.shortLabel).first;
            final canvasText = tester.widget<Text>(canvasTextFinder);
            final canvasBox = tester.widget<Container>(
              find
                  .ancestor(
                    of: canvasTextFinder,
                    matching: find.byType(Container),
                  )
                  .first,
            );
            final canvasBg = AetherColorMath.composite(
              (canvasBox.decoration! as BoxDecoration).color!,
              canvasSurface,
            );
            expect(
              AetherColorMath.contrastRatio(canvasText.style!.color!, canvasBg),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Canvas FileNodeBody badge ${sample.category} in ${brightness.name}',
            );

            // 3. InspectorDetailsTab (inspector)
            await tester.pumpWidget(
              wrapWithTheme(
                brightness,
                SizedBox(
                  width: 340,
                  height: 800,
                  child: InspectorDetailsTab(
                    controller: ctrl,
                    node: fileNode,
                    onOpenMcpSettings: () {},
                  ),
                ),
              ),
            );
            final inspTextFinder = find.text(info.shortLabel).first;
            final inspText = tester.widget<Text>(inspTextFinder);
            final inspBox = tester.widget<Container>(
              find
                  .ancestor(
                    of: inspTextFinder,
                    matching: find.byType(Container),
                  )
                  .first,
            );
            final inspBg = AetherColorMath.composite(
              (inspBox.decoration! as BoxDecoration).color!,
              inspectorSurface,
            );
            expect(
              AetherColorMath.contrastRatio(inspText.style!.color!, inspBg),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Inspector badge ${sample.category} in ${brightness.name}',
            );
          }
        }
      },
    );

    testWidgets(
      'MindMapCanvas boundary and relationship pills render >= 4.5:1 across all 6 presets in light and dark themes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final storage = _MemStorage();
          final ctrl = MindMapController(
            storage: storage,
            persistAppearance: false,
            enableLocalBridge: false,
          );
          await ctrl.initialize();
          addTearDown(ctrl.dispose);
          final project = ctrl.activeProject!;
          final children = project.nodes[project.rootNodeId]!.childrenIds;
          final nodeA = children.first;
          final nodeB = children.length > 1
              ? children[1]
              : ctrl.addChildNode(project.rootNodeId, startEdit: false)!;

          final boundaryId = ctrl.addBoundaryForNodes(
            <String>[nodeA],
            title: '外框测试',
            colorHex: annotationPresetHexes.first,
          )!;
          final relId = ctrl.addRelationship(
            nodeA,
            nodeB,
            label: '联系测试',
            colorHex: annotationPresetHexes.first,
          )!;

          final aetherData = AppTheme.aetherData(brightness: brightness);
          final palette = NodePalette.schemeById(project.canvasStyle.colorSchemeId);
          final canvasBg =
              isDark ? palette.canvasBgDark : palette.canvasBgLight;
          final viewportController = CanvasViewportController();

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.enhanceMaterialTheme(aetherData.toThemeData()),
              builder: (context, child) => AetherTheme(
                data: aetherData,
                child: AetherOverlayHost(child: child!),
              ),
              home: Scaffold(
                body: MindMapCanvas(
                  controller: ctrl,
                  viewportController: viewportController,
                  onEditNote: (_) {},
                  onEditStyle: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          for (final hex in annotationPresetHexes) {
            ctrl.updateBoundary(boundaryId, colorHex: hex);
            ctrl.updateRelationship(relId, colorHex: hex);
            await tester.pumpAndSettle();

            final boundaryFinder = find.byKey(ValueKey('boundary_pill_$boundaryId'));
            expect(boundaryFinder, findsOneWidget);
            final boundaryContainer = tester.widget<Container>(
              find
                  .descendant(
                    of: boundaryFinder,
                    matching: find.byType(Container),
                  )
                  .first,
            );
            final boundaryText = tester.widget<Text>(
              find.descendant(of: boundaryFinder, matching: find.byType(Text)),
            );
            final boundaryBg =
                (boundaryContainer.decoration! as BoxDecoration).color!;
            expect(
              AetherColorMath.contrastRatio(
                boundaryText.style!.color!,
                boundaryBg,
              ),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Rendered boundary pill $hex in ${brightness.name} mode',
            );

            final relFinder = find.byKey(ValueKey('rel_pill_$relId'));
            expect(relFinder, findsOneWidget);
            final relContainer = tester.widget<Container>(
              find
                  .descendant(of: relFinder, matching: find.byType(Container))
                  .first,
            );
            final relText = tester.widget<Text>(
              find.descendant(of: relFinder, matching: find.byType(Text)),
            );
            final relFill = (relContainer.decoration! as BoxDecoration).color!;
            final relEffectiveBg = AetherColorMath.composite(relFill, canvasBg);
            expect(
              AetherColorMath.contrastRatio(
                relText.style!.color!,
                relEffectiveBg,
              ),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Rendered relationship pill $hex in ${brightness.name} mode',
            );
          }
        }
      },
    );

    testWidgets(
      'Completed todo title in ProjectTodoFloatingSidebar and empty property placeholder in InspectorCustomPropsSection render >= 4.5:1',
      (tester) async {
        final storage = _MemStorage();
        final ctrl = MindMapController(
          storage: storage,
          persistAppearance: false,
          enableLocalBridge: false,
        );
        await ctrl.initialize();
        addTearDown(ctrl.dispose);
        final project = ctrl.activeProject!;
        final doneNodeId =
            ctrl.addChildNode(project.rootNodeId, startEdit: false)!;
        ctrl.toggleTask(doneNodeId);
        ctrl.toggleDone(doneNodeId);
        final doneTitle = ctrl.activeProject!.nodes[doneNodeId]!.title;

        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final colors = AppTheme.aetherData(brightness: brightness).colors;
          final todoPanelSurface = isDark
              ? colors.surfaceContainerLow
              : colors.surfaceContainerLowest;
          final inspectorSurface =
              isDark ? colors.surfaceContainer : colors.surface;

          // 1. ProjectTodoFloatingSidebar completed todo
          await tester.pumpWidget(
            wrapWithTheme(
              brightness,
              SizedBox(
                width: 320,
                height: 520,
                child: ProjectTodoFloatingSidebar(
                  controller: ctrl,
                  expanded: true,
                  onToggleExpanded: () {},
                  onFocusNode: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('已完成'));
          await tester.pumpAndSettle();

          final todoRowFinder =
              find.byKey(ValueKey('todo_row_task_$doneNodeId'));
          expect(todoRowFinder, findsOneWidget);
          final todoText = tester.widget<Text>(
            find
                .descendant(of: todoRowFinder, matching: find.text(doneTitle))
                .first,
          );
          expect(todoText.style!.decoration, TextDecoration.lineThrough);
          expect(todoText.style!.color, isNot(colors.onSurface));
          expect(
            AetherColorMath.contrastRatio(
              todoText.style!.color!,
              todoPanelSurface,
            ),
            greaterThanOrEqualTo(4.5),
            reason:
                'Completed todo title contrast in ${brightness.name} mode',
          );

          // 2. InspectorCustomPropsSection empty placeholder
          await tester.pumpWidget(
            wrapWithTheme(
              brightness,
              SizedBox(
                width: 320,
                child: InspectorCustomPropsSection(
                  title: '自定义属性',
                  props: const <String, String>{'负责人': ''},
                  presetKeys: const <String>[],
                  emptyHint: '暂无属性',
                  onUpsert: (_, _, {previousKey}) {},
                  onRemove: (_) {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final placeholderText = tester.widget<Text>(find.text('待填写'));
          expect(placeholderText.style!.color, isNot(colors.onSurface));
          expect(
            AetherColorMath.contrastRatio(
              placeholderText.style!.color!,
              inspectorSurface,
            ),
            greaterThanOrEqualTo(4.5),
            reason:
                'Empty inspector property placeholder contrast in ${brightness.name} mode',
          );
        }
      },
    );

    test(
      'ExMindContrast.onNodeFill keeps crisp white on dark/mid-tone brand fills (>= 3.0:1) and switches light/pastel/bright fills to dark ink (>= 4.5:1) across all palettes',
      () {
        ExMindContrast.clearCache();

        void checkSolidFill(Color bg, String label) {
          final ink = ExMindContrast.onNodeFill(bg);
          final whiteRatio = AetherColorMath.contrastRatio(Colors.white, bg);
          final ratio = AetherColorMath.contrastRatio(ink, bg);
          if (whiteRatio >= ExMindContrast.wcagAaLargeText) {
            expect(
              ink,
              Colors.white,
              reason: '$label (white CR=$whiteRatio) should keep crisp white',
            );
            expect(
              ratio,
              greaterThanOrEqualTo(ExMindContrast.wcagAaLargeText),
              reason: '$label white ink contrast was $ratio',
            );
          } else {
            expect(
              ink.computeLuminance(),
              lessThan(0.2),
              reason: '$label (white CR=$whiteRatio) should switch to dark ink',
            );
            expect(
              ratio,
              greaterThanOrEqualTo(ExMindContrast.wcagAaNormalText),
              reason: '$label dark ink contrast was $ratio',
            );
          }
        }

        // 50 colorGrid50 swatches
        expect(NodePalette.colorGrid50.length, 50);
        for (final hex in NodePalette.colorGrid50) {
          final bg = _parseHex(hex);
          checkSolidFill(bg, 'colorGrid50 $hex');
          final ink = ExMindContrast.onNodeFill(bg);
          final muted = ExMindContrast.resolveMutedInk(ink, bg, alpha: 0.85);
          final minExpected =
              AetherColorMath.contrastRatio(Colors.white, bg) >=
                      ExMindContrast.wcagAaLargeText &&
                  AetherColorMath.contrastRatio(Colors.white, bg) <
                      ExMindContrast.wcagAaNormalText
                  ? ExMindContrast.wcagAaLargeText
                  : ExMindContrast.wcagAaNormalText;
          final mutedRatio = AetherColorMath.contrastRatio(muted, bg);
          expect(
            mutedRatio,
            greaterThanOrEqualTo(minExpected),
            reason: 'colorGrid50 $hex muted ink contrast was $mutedRatio',
          );
        }

        // 28 rainbowPalettes colors
        var rainbowCount = 0;
        for (final palette in NodePalette.rainbowPalettes) {
          for (final bg in palette.colors) {
            rainbowCount++;
            checkSolidFill(
              bg,
              'rainbowPalette ${palette.id} #${bg.toARGB32().toRadixString(16)}',
            );
          }
        }
        expect(rainbowCount, 28);

        // 50 colorSchemes branch colors
        var schemeBranchCount = 0;
        for (final scheme in NodePalette.colorSchemes) {
          for (final bg in scheme.branchColors) {
            schemeBranchCount++;
            checkSolidFill(
              bg,
              'colorScheme ${scheme.id} #${bg.toARGB32().toRadixString(16)}',
            );
          }
        }
        expect(schemeBranchCount, 50);

        // Spot-check mid-tone brand fills keep white text (not flipped to black)
        for (final hex in const <String>[
          '#0284C7',
          '#8B5CF6',
          '#3B6EF5',
          '#6366F1',
          '#C85A48',
          '#5D7FA3',
          '#0D9488',
          '#EA580C',
        ]) {
          final bg = _parseHex(hex);
          expect(
            ExMindContrast.onNodeFill(bg),
            Colors.white,
            reason: 'Mid-tone brand fill $hex should keep white text',
          );
        }

        // Spot-check bright/light fills switch to dark ink with >= 4.5:1
        for (final hex in const <String>[
          '#FFFFFF',
          '#FDE68A',
          '#FBBF24',
          '#4ADE80',
          '#38BDF8',
          '#9CA3AF',
        ]) {
          final bg = _parseHex(hex);
          final ink = ExMindContrast.onNodeFill(bg);
          expect(ink, ExMindContrast.darkInk);
          expect(
            AetherColorMath.contrastRatio(ink, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'Light/bright fill $hex must meet >= 4.5:1',
          );
        }

        // Verify lightweight bounded cache records hits without growing on repeats
        final sizeAfterFirstPass = ExMindContrast.cacheSize;
        expect(sizeAfterFirstPass, greaterThan(0));
        for (final hex in NodePalette.colorGrid50) {
          ExMindContrast.onNodeFill(_parseHex(hex));
        }
        expect(ExMindContrast.cacheSize, sizeAfterFirstPass);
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

        // Verify all 50 colorGrid50 solid fills pass contrast for links, bullets, and muted text
        final lightData = AppTheme.aetherData(brightness: Brightness.light);
        for (final hex in NodePalette.colorGrid50) {
          final bg = _parseHex(hex);
          final ink = ExMindContrast.onNodeFill(bg);
          final isDarkFill = ExMindContrast.isDarkFill(
            resolvedInk: ink,
            background: bg,
          );
          final whiteRatio = AetherColorMath.contrastRatio(Colors.white, bg);
          final minExpected =
              whiteRatio >= ExMindContrast.wcagAaLargeText &&
                      whiteRatio < ExMindContrast.wcagAaNormalText
                  ? ExMindContrast.wcagAaLargeText
                  : ExMindContrast.wcagAaNormalText;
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
            greaterThanOrEqualTo(minExpected),
            reason: 'colorGrid50 $hex bullet contrast failed',
          );
          expect(
            AetherColorMath.contrastRatio(linkColor, bg),
            greaterThanOrEqualTo(minExpected),
            reason: 'colorGrid50 $hex link contrast failed',
          );
          expect(
            AetherColorMath.contrastRatio(mutedColor, bg),
            greaterThanOrEqualTo(minExpected),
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

        // 1. User-explicit style.textColorHex on light solid fill is preserved verbatim (never silently overwritten)
        await pumpCard(
          MindNode(
            id: 'custom_text_1',
            title: 'Explicit custom text',
            style: const NodeStyle(
              fillMode: NodeFillMode.solid,
              fillColorHex: '#FFFFFF',
              textColorHex: '#FDE68A',
            ),
          ),
        );
        final explicitColor1 =
            tester.widget<Text>(find.text('Explicit custom text')).style!.color!;
        expect(explicitColor1, _parseHex('#FDE68A'));

        // 2. User-explicit style.textColorHex on dark solid fill is preserved verbatim
        await pumpCard(
          MindNode(
            id: 'custom_text_2',
            title: 'Explicit dark custom text',
            style: const NodeStyle(
              fillMode: NodeFillMode.solid,
              fillColorHex: '#111827',
              textColorHex: '#1F2937',
            ),
          ),
        );
        final explicitColor2 = tester
            .widget<Text>(find.text('Explicit dark custom text'))
            .style!
            .color!;
        expect(explicitColor2, _parseHex('#1F2937'));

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
