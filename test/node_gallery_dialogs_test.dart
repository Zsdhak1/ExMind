import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_template.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/node_template_dialogs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

Widget _wrapTestApp({
  required Widget home,
  Brightness brightness = Brightness.light,
}) {
  final theme = AppTheme.aetherData(brightness: brightness);
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(theme.toThemeData()),
    builder: (context, child) => AetherTheme(
      data: theme,
      child: AetherOverlayHost(child: child!),
    ),
    home: Scaffold(body: home),
  );
}

void main() {
  test('previewConvertNodeKind 覆盖 8 种类型且不修改原节点、与真实转换一致', () async {
    final source = MindNode(
      id: 'n_src',
      title: '性能优化 92%',
      note: '- [x] 完成首屏缓存\n- [ ] 压测列表滚动\n参考 https://docs.flutter.dev/perf',
      kind: NodeKind.topic,
    );

    // 1. 同类型返回无变更
    final same = previewConvertNodeKind(source, NodeKind.topic);
    expect(same.node.kind, NodeKind.topic);
    expect(same.impactSummary, isEmpty);
    expect(same.usesPlaceholder, isFalse);

    // 2. 逐一预览全部 8 种类型
    final checklistPreview = previewConvertNodeKind(source, NodeKind.checklist);
    expect(checklistPreview.node.payload?.checklistItems, hasLength(3));
    expect(checklistPreview.impactSummary, '提取 3 项清单');
    expect(checklistPreview.usesPlaceholder, isFalse);

    final codePreview = previewConvertNodeKind(source, NodeKind.code);
    expect(codePreview.node.kind, NodeKind.code);
    expect(codePreview.impactSummary, '转为 TEXT 代码');

    final linkPreview = previewConvertNodeKind(source, NodeKind.link);
    expect(linkPreview.node.payload?.linkDomain, 'docs.flutter.dev');
    expect(linkPreview.impactSummary, '提取 docs.flutter.dev');
    expect(linkPreview.usesPlaceholder, isFalse);

    final plainNoUrl = MindNode(id: 'n_plain', title: '无网址标题');
    expect(
      previewConvertNodeKind(plainNoUrl, NodeKind.link).usesPlaceholder,
      isTrue,
    );

    final metricPreview = previewConvertNodeKind(source, NodeKind.metric);
    expect(metricPreview.node.payload?.metricValue, '92');
    expect(metricPreview.node.payload?.metricUnit, '%');
    expect(metricPreview.impactSummary, '提取数值 92%');

    final calloutPreview = previewConvertNodeKind(source, NodeKind.callout);
    expect(calloutPreview.node.payload?.calloutTone, 'decision');
    expect(calloutPreview.impactSummary, '转为决策标注');

    final fileNoAtt = previewConvertNodeKind(source, NodeKind.file);
    expect(fileNoAtt.usesPlaceholder, isTrue);
    expect(fileNoAtt.impactSummary, '无附件，生成文件占位');

    final imgNoAtt = previewConvertNodeKind(source, NodeKind.image);
    expect(imgNoAtt.usesPlaceholder, isTrue);
    expect(imgNoAtt.impactSummary, '无图片附件，生成占位图');

    // 含附件节点升格非占位
    final withAtts = source.copyWith(
      attachments: const [
        AttachmentRef(
          id: 'att_pdf',
          name: 'report.pdf',
          localPath: '/tmp/report.pdf',
          mimeType: 'application/pdf',
        ),
        AttachmentRef(
          id: 'att_img',
          name: 'cover.png',
          localPath: '/tmp/cover.png',
          mimeType: 'image/png',
        ),
      ],
    );
    final fileWithAtt = previewConvertNodeKind(withAtts, NodeKind.file);
    expect(fileWithAtt.usesPlaceholder, isFalse);
    expect(fileWithAtt.node.title, 'report.pdf');
    final imgWithAtt = previewConvertNodeKind(withAtts, NodeKind.image);
    expect(imgWithAtt.usesPlaceholder, isFalse);
    expect(imgWithAtt.node.payload?.imageLocalPath, '/tmp/cover.png');

    // 原节点未被修改
    expect(source.kind, NodeKind.topic);
    expect(source.title, '性能优化 92%');
    expect(source.payload, isNull);
    expect(source.attachments, isEmpty);

    // 3. 逆向沉降说明验证
    expect(
      previewConvertNodeKind(checklistPreview.node, NodeKind.topic).impactSummary,
      contains('原清单已保留至备注'),
    );
    expect(
      previewConvertNodeKind(codePreview.node, NodeKind.topic).impactSummary,
      contains('原代码已保留至备注'),
    );
    expect(
      previewConvertNodeKind(linkPreview.node, NodeKind.topic).impactSummary,
      contains('原链接已保留至备注'),
    );
    expect(
      previewConvertNodeKind(metricPreview.node, NodeKind.topic).impactSummary,
      contains('原指标已保留至备注'),
    );
    expect(
      previewConvertNodeKind(fileWithAtt.node, NodeKind.topic).impactSummary,
      contains('原文件已保留至附件'),
    );
    expect(
      previewConvertNodeKind(imgWithAtt.node, NodeKind.topic).impactSummary,
      contains('原图片已保留至附件'),
    );

    // 4. 与 controller.convertNodeKind 结果一致
    final ctrl = MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);
    final childId = ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false)!;
    ctrl.updateNodePayload(
      childId,
      NodePayload(),
      title: source.title,
      note: source.note,
    );
    final realBefore = ctrl.activeProject!.nodes[childId]!;
    final expected = previewConvertNodeKind(realBefore, NodeKind.checklist);
    expect(ctrl.convertNodeKind(childId, NodeKind.checklist), isTrue);
    final actual = ctrl.activeProject!.nodes[childId]!;
    expect(actual.kind, expected.node.kind);
    expect(actual.title, expected.node.title);
    expect(
      actual.payload?.checklistItems.map((e) => (e.text, e.isDone)).toList(),
      expected.node.payload?.checklistItems.map((e) => (e.text, e.isDone)).toList(),
    );
  });

  testWidgets('ConvertNodeKindDialog 支持单击预览影响条、按钮确认、双击直达及窄屏无溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final src = MindNode(
      id: 'n1',
      title: '发布清单 80%',
      note: '- [x] 完成单测\n- [ ] 打包验证\nhttps://example.com/release',
    );
    NodeKind? picked;
    await tester.pumpWidget(
      _wrapTestApp(
        home: Builder(
          builder: (ctx) => AetherButton(
            label: '打开转换',
            onPressed: () async {
              picked = await showConvertNodeKindDialog(
                ctx,
                currentKind: src.kind,
                sourceNode: src,
              );
            },
          ),
        ),
      ),
    );

    // 1. 打开弹窗：8 张卡片齐全，确认按钮初始禁用
    await tester.tap(find.text('打开转换'));
    await tester.pumpAndSettle();
    for (final k in NodeKind.values) {
      expect(find.byKey(ValueKey('convert_kind_${k.name}')), findsOneWidget);
    }
    final confirmFinder = find.byKey(const ValueKey('confirm_convert_kind_btn'));
    expect(tester.widget<AetherButton>(confirmFinder).onPressed, isNull);
    expect(find.byKey(const ValueKey('convert_kind_impact_strip')), findsNothing);

    // 2. 单击「微型清单」更新单行变更提示且不关闭弹窗
    await tester.tap(find.byKey(const ValueKey('convert_kind_checklist')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('convert_node_kind_dialog')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('convert_kind_impact_strip')),
        matching: find.text('提取 3 项清单'),
      ),
      findsOneWidget,
    );
    expect(find.text('转换'), findsOneWidget);

    // 3. 点击确认按钮返回 NodeKind.checklist
    await tester.tap(confirmFinder);
    await tester.pumpAndSettle();
    expect(picked, NodeKind.checklist);

    // 4. 再次打开并双击「代码片段」立即确认返回
    picked = null;
    await tester.tap(find.text('打开转换'));
    await tester.pumpAndSettle();
    final codeTile = find.byKey(const ValueKey('convert_kind_code'));
    await tester.tap(codeTile);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(codeTile);
    await tester.pumpAndSettle();
    expect(picked, NodeKind.code);
    expect(tester.takeException(), isNull);

    // 5. 窄屏 360x720 无溢出
    await tester.binding.setSurfaceSize(const Size(360, 720));
    await tester.tap(find.text('打开转换'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('convert_node_kind_dialog')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('NodeTemplatePickerDialog 支持分类筛选、搜索、单击插入、删除自定义及窄屏无溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1024, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final deleted = <String>[];
    final customTpl = NodeTemplate(
      id: 'tpl_my_review',
      name: '我的周会复盘',
      description: '含本周亮点与下周计划',
      category: NodeTemplateCategory.custom,
      primaryKind: NodeKind.topic,
      rootSpec: const NodeTemplateNodeSpec(
        title: '周会复盘',
        children: [
          NodeTemplateNodeSpec(title: '本周亮点'),
          NodeTemplateNodeSpec(title: '下周计划'),
        ],
      ),
    );
    NodeTemplate? picked;

    await tester.pumpWidget(
      _wrapTestApp(
        home: Builder(
          builder: (ctx) => AetherButton(
            label: '打开模板',
            onPressed: () async {
              picked = await showNodeTemplatePickerDialog(
                ctx,
                customTemplates: [customTpl],
                onDeleteCustomTemplate: deleted.add,
              );
            },
          ),
        ),
      ),
    );

    // 1. 打开并校验分类筛选
    await tester.tap(find.text('打开模板'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_template_picker_dialog')), findsOneWidget);
    expect(find.byKey(const ValueKey('template_filter_custom')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('template_filter_subtree')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('template_item_tpl_tree_rfc')), findsOneWidget);
    expect(find.byKey(const ValueKey('template_item_tpl_checklist')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('template_filter_custom')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('template_item_tpl_my_review')), findsOneWidget);

    // 2. 删除自定义模板
    await tester.tap(find.bySemanticsLabel('删除模板 我的周会复盘'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(deleted, ['tpl_my_review']);
    expect(find.byKey(const ValueKey('template_item_tpl_my_review')), findsNothing);

    // 3. 搜索并单击插入
    final searchField = find.descendant(
      of: find.byType(AetherTextField),
      matching: find.byType(EditableText),
    );
    await tester.enterText(searchField, '指标');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('template_item_tpl_metric')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('template_item_tpl_metric')));
    await tester.pumpAndSettle();
    expect(picked?.id, 'tpl_metric');
    expect(tester.takeException(), isNull);

    // 4. 窄屏 360x720 无溢出
    await tester.binding.setSurfaceSize(const Size(360, 720));
    await tester.tap(find.text('打开模板'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_template_picker_dialog')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
