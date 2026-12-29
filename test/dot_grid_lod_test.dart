import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:exmind/canvas/edge_painter.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _InMemoryStorage implements ProjectStorageRepository {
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
  Future<String> getStorageDescription() async => 'memory://dot-grid-test';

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
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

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
    for (final id in nodeIds) {
      _chats.remove(id);
      _chats.remove('$projectId::$id');
    }
  }
}

void main() {
  group('DotGridLod 缩放自适应 LOD 数学与连续性验证', () {
    const config = DotGridLodConfig();

    test('跨 8 个数量级缩放区间（0.001x ~ 1000x）网格屏幕密度始终处于可读恒定带', () {
      const scales = <double>[
        0.001,
        0.01,
        0.05,
        0.1,
        0.25,
        0.3214,
        0.5,
        0.6428,
        0.75,
        1.0,
        1.2857,
        1.5,
        2.0,
        2.5,
        5.0,
        12.5,
        100.0,
        1000.0,
      ];

      for (final s in scales) {
        final lod = DotGridLod.compute(s, config: config);
        // 细网格屏幕步长严格保持在 [D_min, 2 * D_min]
        expect(
          lod.fineScreenStep,
          inInclusiveRange(
            config.minFineScreenStep - 1e-9,
            config.minFineScreenStep * 2.0 + 1e-9,
          ),
          reason: 'scale=$s 细网格间距超出可读区间',
        );
        expect(lod.midScreenStep, closeTo(lod.fineScreenStep * 2.0, 1e-9));
        expect(lod.majorScreenStep, closeTo(lod.fineScreenStep * 4.0, 1e-9));
        // 中级与主参考点始终清晰可见，不会因缩小而消失或挤成一团
        expect(lod.midAlpha, greaterThanOrEqualTo(config.midMinAlpha - 1e-9));
        expect(lod.majorAlpha, closeTo(config.majorAlpha, 1e-9));
      }
    });

    test('跨全部倍频切换边界满足 C⁰ / C¹ 连续性（无视觉跳变、闪烁或密度突变）', () {
      // 测试 k = -6..+6 共 13 个倍频切换临界缩放值
      for (var k = -6; k <= 6; k++) {
        final boundaryScale =
            (config.minFineScreenStep / config.baseWorldStep) * math.pow(2.0, k);
        final below = DotGridLod.compute(
          boundaryScale * (1.0 - 1e-6),
          config: config,
        );
        final above = DotGridLod.compute(
          boundaryScale * (1.0 + 1e-6),
          config: config,
        );

        // 跨越边界时倍频索引恰好差 1
        expect(below.octaveLevel - above.octaveLevel, 1);

        // 在细网格步长下遍历 [-8..8] × [-8..8] 全部世界格点（覆盖细/中/主全部角色切换）
        final testUnit = above.fineWorldStep;
        for (var ix = -8; ix <= 8; ix++) {
          for (var iy = -8; iy <= 8; iy++) {
            final worldPt = Offset(ix * testUnit, iy * testUnit);
            final evalBelow = below.evaluateWorldPoint(worldPt);
            final evalAbove = above.evaluateWorldPoint(worldPt);

            // 每个世界点的不透明度在边界两侧完全连续
            expect(
              (evalAbove.alpha - evalBelow.alpha).abs(),
              lessThan(1e-4),
              reason:
                  'boundary k=$k point=($ix,$iy) alpha jump: ${evalBelow.alpha} -> ${evalAbove.alpha}',
            );

            // 可见点（alpha > 1e-4）的半径在边界两侧完全连续
            if (evalAbove.alpha > 1e-4 || evalBelow.alpha > 1e-4) {
              expect(
                (evalAbove.radius - evalBelow.radius).abs(),
                lessThan(1e-4),
                reason:
                    'boundary k=$k point=($ix,$iy) radius jump: ${evalBelow.radius} -> ${evalAbove.radius}',
              );
            }
          }
        }
      }
    });

    test('锚点缩放与超大平移量下零相位漂移，网格点严格锁定世界坐标', () {
      const anchor = Offset(517.35, 389.6);
      var scale = 1.0;
      var pan = const Offset(-128453.75, 96421.25);

      // 选取一组处于粗/中/细不同层级的世界锚点
      final worldPoints = <Offset>[
        const Offset(0, 0),
        const Offset(28, 56),
        const Offset(-112, 224),
        const Offset(448, -896),
      ];

      // 连续跨越多个倍频做 50 次锚点缩放（先缩到 ~0.08x，再放大到 ~8x）
      final factors = <double>[
        ...List<double>.filled(25, 0.90),
        ...List<double>.filled(25, 1.20),
      ];

      final focalWorldInitial = (anchor - pan) / scale;
      for (final factor in factors) {
        final nextScale = scale * factor;
        final focalWorld = (anchor - pan) / scale;
        pan = anchor - focalWorld * nextScale;
        scale = nextScale;

        // 1. 缩放锚点本身映射回世界坐标零漂移
        final screenOfAnchorWorld = focalWorldInitial * scale + pan;
        expect((screenOfAnchorWorld - anchor).distance, lessThan(1e-6));

        // 2. 折算后的主网格原点与任意世界网格点严格相位同余（零相位漂移）
        final lod = DotGridLod.compute(scale, config: config);
        final origin = lod.wrappedMajorOrigin(pan);
        expect(origin.dx, inInclusiveRange(0.0, lod.majorScreenStep));
        expect(origin.dy, inInclusiveRange(0.0, lod.majorScreenStep));

        for (final wp in worldPoints) {
          final eval = lod.evaluateWorldPoint(wp);
          if (eval.tier == null) continue;

          final exactScreen = wp * scale + pan;
          final ix = ((exactScreen.dx - origin.dx) / lod.fineScreenStep).round();
          final iy = ((exactScreen.dy - origin.dy) / lod.fineScreenStep).round();
          final renderedScreen = Offset(
            origin.dx + ix * lod.fineScreenStep,
            origin.dy + iy * lod.fineScreenStep,
          );

          expect(
            (renderedScreen - exactScreen).distance,
            lessThan(1e-6),
            reason: 'scale=$scale wp=$wp 出现相位漂移',
          );

          // 折算后的格点索引必须保持相同的模 2 / 模 4 层级归属
          final renderedTier = (ix & 3) == 0 && (iy & 3) == 0
              ? DotGridTier.major
              : ((ix & 1) == 0 && (iy & 1) == 0
                  ? DotGridTier.mid
                  : DotGridTier.fine);
          expect(renderedTier, eval.tier);
        }
      }
    });

    test('全缩放区间绘制点数严格有界，无缩放比例剧烈波动或低倍率截断消失', () {
      const viewport = Size(1920, 1080);
      var minPts = 1 << 30;
      var maxPts = 0;

      for (var i = 0; i < 40; i++) {
        // 对数均匀采样 0.005x ~ 500x
        final s = 0.005 * math.pow(100000.0, i / 39.0);
        final lod = DotGridLod.compute(s, config: config);
        final pts = lod.estimateVisiblePointCount(
          viewport,
          Offset(i * 37.5, -i * 19.25),
        );
        if (pts < minPts) minPts = pts;
        if (pts > maxPts) maxPts = pts;
      }

      // 任意缩放比例下都可见（不会在 0.25x 截断消失）且总点数稳定有上界
      expect(minPts, greaterThan(1200));
      expect(maxPts, lessThan(7500));
      expect(maxPts / minPts, lessThan(4.5));
    });

    test('CanvasGridPainter 回退路径在 120 帧连续缩放/平移与低倍率下稳定绘制零异常', () {
      final camera = CanvasCameraNotifier();
      final painter = CanvasGridPainter(
        camera: camera,
        dotColor: const Color(0x21000000),
        devicePixelRatio: 2.0,
      );

      for (var frame = 0; frame < 120; frame++) {
        final s = 0.05 * math.pow(200.0, frame / 119.0); // 0.05x -> 10x
        camera.setTransform(Offset(frame * 13.7, -frame * 9.3), s);

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        painter.paint(canvas, const Size(1920, 1080));
        final picture = recorder.endRecording();
        picture.dispose();
      }

      camera.dispose();
    });
  });

  testWidgets('画布集成：CanvasDotGridLayer 挂载并在 25%~250% 滚轮缩放全程保持平滑零异常',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _InMemoryStorage()));
    await tester.pumpAndSettle();

    expect(find.byType(CanvasDotGridLayer), findsOneWidget);

    final canvasRect = tester.getRect(find.byType(MindMapCanvas));
    final focal = canvasRect.center;

    // 连续缩小至最低倍率（25%），验证低倍率下点阵仍正常渲染不消失、不报错
    for (var i = 0; i < 18; i++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(0, 120),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    // 连续放大至最高倍率（250%），跨越多个 LOD 倍频边界
    for (var i = 0; i < 30; i++) {
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(0, -120),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();

    expect(find.byType(CanvasDotGridLayer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
