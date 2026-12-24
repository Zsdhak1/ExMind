import 'dart:convert';

import 'mind_node.dart';

/// 节点模板分类。
enum NodeTemplateCategory {
  single,
  subtree,
  custom,
}

/// 子树模板的递归节点草图。
class NodeTemplateNodeSpec {
  const NodeTemplateNodeSpec({
    required this.title,
    this.kind = NodeKind.topic,
    this.payload,
    this.isTask = false,
    this.isDeliverable = false,
    this.note = '',
    this.style = const NodeStyle(),
    this.children = const <NodeTemplateNodeSpec>[],
  });

  final String title;
  final NodeKind kind;
  final NodePayload? payload;
  final bool isTask;
  final bool isDeliverable;
  final String note;
  final NodeStyle style;
  final List<NodeTemplateNodeSpec> children;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'title': title,
      if (kind != NodeKind.topic) 'kind': kind.name,
      if (payload != null) 'payload': payload!.toJson(),
      if (isTask) 'isTask': true,
      if (isDeliverable) 'isDeliverable': true,
      if (note.isNotEmpty) 'note': note,
      if (!style.isEmpty) 'style': style.toJson(),
      if (children.isNotEmpty)
        'children': children.map((e) => e.toJson()).toList(),
    };
  }

  factory NodeTemplateNodeSpec.fromJson(Map<String, dynamic> json) {
    final rawKind = json['kind'] as String?;
    final kind = NodeKind.values.firstWhere(
      (k) => k.name == rawKind,
      orElse: () => NodeKind.topic,
    );
    final rawPayload = json['payload'] as Map<String, dynamic>?;
    final rawChildren = json['children'] as List<dynamic>? ?? const <dynamic>[];
    return NodeTemplateNodeSpec(
      title: json['title'] as String? ?? '新主题',
      kind: kind,
      payload: rawPayload == null ? null : NodePayload.fromJson(rawPayload),
      isTask: json['isTask'] as bool? ?? false,
      isDeliverable: json['isDeliverable'] as bool? ?? false,
      note: json['note'] as String? ?? '',
      style: NodeStyle.fromJson(json['style'] as Map<String, dynamic>?),
      children: rawChildren
          .whereType<Map<String, dynamic>>()
          .map(NodeTemplateNodeSpec.fromJson)
          .toList(),
    );
  }
}

/// 内置或用户自定义节点模板定义。
class NodeTemplate {
  const NodeTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.primaryKind,
    required this.rootSpec,
    this.requiresImagePicker = false,
    this.requiresFilePicker = false,
  });

  final String id;
  final String name;
  final String description;
  final NodeTemplateCategory category;
  final NodeKind primaryKind;
  final NodeTemplateNodeSpec rootSpec;
  final bool requiresImagePicker;
  final bool requiresFilePicker;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'description': description,
      'category': category.name,
      'primaryKind': primaryKind.name,
      'rootSpec': rootSpec.toJson(),
    };
  }

  factory NodeTemplate.fromJson(Map<String, dynamic> json) {
    final rawCat = json['category'] as String?;
    final category = NodeTemplateCategory.values.firstWhere(
      (c) => c.name == rawCat,
      orElse: () => NodeTemplateCategory.custom,
    );
    final rawKind = json['primaryKind'] as String?;
    final kind = NodeKind.values.firstWhere(
      (k) => k.name == rawKind,
      orElse: () => NodeKind.topic,
    );
    return NodeTemplate(
      id: json['id'] as String? ?? 'tpl_custom',
      name: json['name'] as String? ?? '自定义模板',
      description: json['description'] as String? ?? '',
      category: category,
      primaryKind: kind,
      rootSpec: NodeTemplateNodeSpec.fromJson(
        json['rootSpec'] as Map<String, dynamic>? ?? const <String, dynamic>{},
      ),
    );
  }

  static String encodeCustomList(List<NodeTemplate> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<NodeTemplate> decodeCustomList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <NodeTemplate>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <NodeTemplate>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(NodeTemplate.fromJson)
          .toList();
    } catch (_) {
      return const <NodeTemplate>[];
    }
  }
}

/// ExMind 内置节点模板库（单节点形态 + 高频子树结构）。
class BuiltinNodeTemplates {
  const BuiltinNodeTemplates._();

  static final List<NodeTemplate> all = <NodeTemplate>[
    // ── 单节点模板 ──
    const NodeTemplate(
      id: 'tpl_topic',
      name: '普通主题',
      description: '标准 Markdown 思维导图节点',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.topic,
      rootSpec: NodeTemplateNodeSpec(title: '新主题'),
    ),
    const NodeTemplate(
      id: 'tpl_task',
      name: '可执行任务',
      description: '带勾选框并自动汇总父级进度的任务节点',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.topic,
      rootSpec: NodeTemplateNodeSpec(title: '待办任务', isTask: true),
    ),
    NodeTemplate(
      id: 'tpl_image',
      name: '图片节点',
      description: '选取本地图片作为独立节点插入，支持收起与灯箱',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.image,
      requiresImagePicker: true,
      rootSpec: NodeTemplateNodeSpec(
        title: '图片节点',
        kind: NodeKind.image,
        payload: NodePayload(displayWidth: 248),
      ),
    ),
    NodeTemplate(
      id: 'tpl_file',
      name: '文件节点',
      description: '选取本地文件并选择卡片形态或 PDF/PPTX 直接预览',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.file,
      requiresFilePicker: true,
      rootSpec: NodeTemplateNodeSpec(
        title: '文件节点',
        kind: NodeKind.file,
        payload: NodePayload(fileDisplayMode: FileNodeDisplayMode.badgeCard),
      ),
    ),
    NodeTemplate(
      id: 'tpl_checklist',
      name: '微型清单卡',
      description: '单节点内维护多条轻量勾选项，自动同步至项目 Todo',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.checklist,
      rootSpec: NodeTemplateNodeSpec(
        title: '执行清单',
        kind: NodeKind.checklist,
        payload: NodePayload(
          checklistItems: const <NodeChecklistItem>[
            NodeChecklistItem(id: 'c1', text: '明确目标边界'),
            NodeChecklistItem(id: 'c2', text: '完成核心实现'),
            NodeChecklistItem(id: 'c3', text: '自测并验证边界'),
          ],
        ),
      ),
    ),
    NodeTemplate(
      id: 'tpl_code',
      name: '代码 / 命令片段',
      description: '带语言标识、一键复制与收起收纳的等宽代码卡片',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.code,
      rootSpec: NodeTemplateNodeSpec(
        title: '构建与测试命令',
        kind: NodeKind.code,
        payload: NodePayload(
          codeLanguage: 'bash',
          codeContent: 'flutter analyze\nflutter test',
          displayWidth: 272,
        ),
      ),
    ),
    NodeTemplate(
      id: 'tpl_link',
      name: '网页书签卡',
      description: '收藏参考文档、PR、设计稿链接，一键直达浏览器',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.link,
      rootSpec: NodeTemplateNodeSpec(
        title: '参考文档链接',
        kind: NodeKind.link,
        payload: NodePayload(
          linkUrl: 'https://docs.flutter.dev',
          linkDomain: 'docs.flutter.dev',
          linkDescription: '点击右上角图标编辑链接或在浏览器中打开',
        ),
      ),
    ),
    NodeTemplate(
      id: 'tpl_metric',
      name: '关键指标卡',
      description: '记录当前值、目标值与达成进度，可透出到成果总结',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.metric,
      rootSpec: NodeTemplateNodeSpec(
        title: '核心性能指标',
        kind: NodeKind.metric,
        payload: NodePayload(
          metricValue: '60',
          metricTarget: '60',
          metricUnit: 'FPS',
          metricProgress: 1.0,
        ),
      ),
    ),
    NodeTemplate(
      id: 'tpl_callout',
      name: '决策 / 风险标注',
      description: '低饱和语义色标卡，突出架构决策、风险与阻塞项',
      category: NodeTemplateCategory.single,
      primaryKind: NodeKind.callout,
      rootSpec: NodeTemplateNodeSpec(
        title: '关键决策结论',
        kind: NodeKind.callout,
        note: '在此记录决策背景、权衡依据与后续跟进事项。',
        payload: NodePayload(calloutTone: 'decision'),
      ),
    ),

    // ── 常用子树结构模板 ──
    NodeTemplate(
      id: 'tpl_tree_rfc',
      name: '方案评审三段式',
      description: '含背景目标、方案对比、风险标注卡的完整决策分支',
      category: NodeTemplateCategory.subtree,
      primaryKind: NodeKind.topic,
      rootSpec: NodeTemplateNodeSpec(
        title: '技术方案评审',
        children: <NodeTemplateNodeSpec>[
          const NodeTemplateNodeSpec(title: '背景与核心目标'),
          const NodeTemplateNodeSpec(
            title: '备选方案对比',
            children: <NodeTemplateNodeSpec>[
              NodeTemplateNodeSpec(title: '方案 A（推荐）'),
              NodeTemplateNodeSpec(title: '方案 B（备选）'),
            ],
          ),
          NodeTemplateNodeSpec(
            title: '风险与最终决策',
            kind: NodeKind.callout,
            note: '记录核心风险点与已确认的缓解措施。',
            payload: NodePayload(calloutTone: 'risk'),
          ),
        ],
      ),
    ),
    NodeTemplate(
      id: 'tpl_tree_debug',
      name: '缺陷排查与修复卡',
      description: '含现象、排查清单与验证命令的研发排障子树',
      category: NodeTemplateCategory.subtree,
      primaryKind: NodeKind.topic,
      rootSpec: NodeTemplateNodeSpec(
        title: '问题排查记录',
        isTask: true,
        children: <NodeTemplateNodeSpec>[
          const NodeTemplateNodeSpec(title: '复现路径与根因'),
          NodeTemplateNodeSpec(
            title: '修复检查清单',
            kind: NodeKind.checklist,
            payload: NodePayload(
              checklistItems: const <NodeChecklistItem>[
                NodeChecklistItem(id: 'd1', text: '定位根因并补充复现单测'),
                NodeChecklistItem(id: 'd2', text: '实施最小修复'),
                NodeChecklistItem(id: 'd3', text: '全量回归通过'),
              ],
            ),
          ),
          NodeTemplateNodeSpec(
            title: '回归验证命令',
            kind: NodeKind.code,
            payload: NodePayload(
              codeLanguage: 'bash',
              codeContent: 'flutter test',
              displayWidth: 260,
            ),
          ),
        ],
      ),
    ),
    NodeTemplate(
      id: 'tpl_tree_milestone',
      name: '里程碑交付包',
      description: '含核心交付物 ★、关键指标卡与参考资料书签',
      category: NodeTemplateCategory.subtree,
      primaryKind: NodeKind.topic,
      rootSpec: NodeTemplateNodeSpec(
        title: '阶段里程碑交付',
        isTask: true,
        isDeliverable: true,
        children: <NodeTemplateNodeSpec>[
          NodeTemplateNodeSpec(
            title: '验收指标',
            kind: NodeKind.metric,
            payload: NodePayload(
              metricValue: '0',
              metricTarget: '100',
              metricUnit: '%',
              metricProgress: 0.0,
            ),
          ),
          NodeTemplateNodeSpec(
            title: '参考资料',
            kind: NodeKind.link,
            payload: NodePayload(
              linkUrl: 'https://github.com',
              linkDomain: 'github.com',
              linkDescription: '相关仓库、设计稿或评测文档',
            ),
          ),
        ],
      ),
    ),
  ];
}
