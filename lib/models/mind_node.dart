import 'dart:ui';

import 'node_payload.dart';

export 'node_payload.dart';

const Object _unset = Object();

/// 卡片视觉风格（向后兼容旧版 JSON）。
enum NodeCardVariant {
  accentBar,
  softFill,
  solidEmphasis,
  minimalUnderline,
}

/// 节点外框形状（内置 9 种高频基础形状）。
enum NodeShape {
  roundedRect,
  rect,
  capsule,
  ellipse,
  diamond,
  parallelogram,
  hexagon,
  underline,
  doubleUnderline,
}

/// 节点填充方式。
enum NodeFillMode {
  solid,
  soft,
  none,
}

/// 节点边框样式。
enum NodeBorderStyle {
  solid,
  dashed,
  none,
}

/// 线条粗细 5 档（边框与分支线共用）。
enum NodeLineWeight {
  extraThin,
  thin,
  medium,
  thick,
  extraThick,
}

extension NodeLineWeightX on NodeLineWeight {
  double get strokeWidth => switch (this) {
        NodeLineWeight.extraThin => 0.85,
        NodeLineWeight.thin => 1.35,
        NodeLineWeight.medium => 2.0,
        NodeLineWeight.thick => 2.8,
        NodeLineWeight.extraThick => 3.8,
      };

  String get label => switch (this) {
        NodeLineWeight.extraThin => '极细',
        NodeLineWeight.thin => '细',
        NodeLineWeight.medium => '中等',
        NodeLineWeight.thick => '粗',
        NodeLineWeight.extraThick => '极粗',
      };
}

/// 卡片文字对齐方式。
enum NodeTextAlign {
  left,
  center,
  right,
}

/// 卡片宽度档位。
enum NodeWidthTier {
  compact,
  standard,
  wide,
}

/// 连线风格。
enum EdgeStyle {
  bezier,
  orthogonal,
  dashed,
  none,
}

/// 分支线终点箭头/装饰样式。
enum BranchEndpointStyle {
  none,
  dot,
  arrow,
  triangle,
  square,
  diamond,
}

/// 次级节点自动编号格式。
enum NodeNumberingStyle {
  none,
  decimal,
  upperAlpha,
  lowerAlpha,
  roman,
}

/// 节点优先级（支持四档语义分级，向后兼容旧版 JSON）。
enum NodePriority {
  urgent,
  high,
  medium,
  low,
}

extension NodePriorityX on NodePriority {
  String get label => switch (this) {
        NodePriority.urgent => '紧急',
        NodePriority.high => '高',
        NodePriority.medium => '中',
        NodePriority.low => '低',
      };

  String get shortLabel => switch (this) {
        NodePriority.urgent => 'P0',
        NodePriority.high => 'P1',
        NodePriority.medium => 'P2',
        NodePriority.low => 'P3',
      };

  Color get color => switch (this) {
        NodePriority.urgent => const Color(0xFFDC2626),
        NodePriority.high => const Color(0xFFEA580C),
        NodePriority.medium => const Color(0xFFD97706),
        NodePriority.low => const Color(0xFF2563EB),
      };
}

/// 节点外观样式配置，所有字段均可选，保持 JSON 文件精简且向下兼容。
class NodeStyle {
  const NodeStyle({
    this.variant,
    this.accentColorHex,
    this.emoji,
    this.fontSize,
    this.borderRadius,
    this.widthTier,
    this.edgeStyle,
    this.shape,
    this.fillMode,
    this.fillColorHex,
    this.borderStyle,
    this.borderColorHex,
    this.borderWidth,
    this.fixedWidth,
    this.fontWeightName,
    this.textColorHex,
    this.textAlign,
    this.branchEndpoint,
    this.branchLineWeight,
    this.branchTapered,
    this.branchColorHex,
    this.numberingStyle,
    this.branchColorSlot,
  });

  // ── 已有基础字段（保持兼容）──
  final NodeCardVariant? variant;
  final String? accentColorHex;
  final String? emoji;
  final double? fontSize;
  final double? borderRadius;
  final NodeWidthTier? widthTier;
  final EdgeStyle? edgeStyle;

  // ── 精细节点视觉样式字段 ──
  final NodeShape? shape;
  final NodeFillMode? fillMode;
  final String? fillColorHex;
  final NodeBorderStyle? borderStyle;
  final String? borderColorHex;
  final NodeLineWeight? borderWidth;
  final double? fixedWidth;
  final String? fontWeightName; // light / regular / medium / bold
  final String? textColorHex;
  final NodeTextAlign? textAlign;
  final BranchEndpointStyle? branchEndpoint;
  final NodeLineWeight? branchLineWeight;
  final bool? branchTapered;
  final String? branchColorHex;
  final NodeNumberingStyle? numberingStyle;

  /// 一级分支绑定的稳定色盘槽位（重排、删除、分离后分支颜色不漂移，切色盘仍可联动）。
  final int? branchColorSlot;

  bool get isEmpty =>
      variant == null &&
      accentColorHex == null &&
      emoji == null &&
      fontSize == null &&
      borderRadius == null &&
      widthTier == null &&
      edgeStyle == null &&
      shape == null &&
      fillMode == null &&
      fillColorHex == null &&
      borderStyle == null &&
      borderColorHex == null &&
      borderWidth == null &&
      fixedWidth == null &&
      fontWeightName == null &&
      textColorHex == null &&
      textAlign == null &&
      branchEndpoint == null &&
      branchLineWeight == null &&
      branchTapered == null &&
      branchColorHex == null &&
      numberingStyle == null &&
      branchColorSlot == null;

  /// 为新建子节点或同级节点继承视觉样式（剔除 emoji、固定宽、编号、色槽及 `EdgeStyle.none`）。
  NodeStyle inheritedForNewNode({required bool fromRoot}) {
    if (fromRoot) return const NodeStyle();
    return NodeStyle(
      variant: variant,
      accentColorHex: accentColorHex,
      fontSize: fontSize,
      borderRadius: borderRadius,
      widthTier: widthTier,
      edgeStyle: edgeStyle == EdgeStyle.none ? null : edgeStyle,
      shape: shape,
      fillMode: fillMode,
      fillColorHex: fillColorHex,
      borderStyle: borderStyle,
      borderColorHex: borderColorHex,
      borderWidth: borderWidth,
      fontWeightName: fontWeightName,
      textColorHex: textColorHex,
      textAlign: textAlign,
      branchEndpoint: branchEndpoint,
      branchLineWeight: branchLineWeight,
      branchTapered: branchTapered,
      branchColorHex: branchColorHex,
    );
  }

  /// 清空外观覆盖，但保留自由节点的 `EdgeStyle.none` 与自身绑定的 `branchColorSlot`。
  NodeStyle resetVisualStylePreservingStructure() {
    return NodeStyle(
      edgeStyle: edgeStyle == EdgeStyle.none ? EdgeStyle.none : null,
      branchColorSlot: branchColorSlot,
    );
  }

  /// 从格式刷/父节点同步视觉样式，保护目标节点自由态 `EdgeStyle.none`、自身色槽及可选 Emoji。
  NodeStyle appliedFromStyleSource(
    NodeStyle source, {
    required bool targetIsFloating,
    bool preserveEmoji = true,
  }) {
    return source.copyWith(
      edgeStyle: targetIsFloating
          ? EdgeStyle.none
          : (source.edgeStyle == EdgeStyle.none ? null : source.edgeStyle),
      branchColorSlot: branchColorSlot,
      emoji: preserveEmoji ? emoji : source.emoji,
    );
  }

  NodeStyle copyWith({
    Object? variant = _unset,
    Object? accentColorHex = _unset,
    Object? emoji = _unset,
    Object? fontSize = _unset,
    Object? borderRadius = _unset,
    Object? widthTier = _unset,
    Object? edgeStyle = _unset,
    Object? shape = _unset,
    Object? fillMode = _unset,
    Object? fillColorHex = _unset,
    Object? borderStyle = _unset,
    Object? borderColorHex = _unset,
    Object? borderWidth = _unset,
    Object? fixedWidth = _unset,
    Object? fontWeightName = _unset,
    Object? textColorHex = _unset,
    Object? textAlign = _unset,
    Object? branchEndpoint = _unset,
    Object? branchLineWeight = _unset,
    Object? branchTapered = _unset,
    Object? branchColorHex = _unset,
    Object? numberingStyle = _unset,
    Object? branchColorSlot = _unset,
  }) {
    return NodeStyle(
      variant: identical(variant, _unset)
          ? this.variant
          : variant as NodeCardVariant?,
      accentColorHex: identical(accentColorHex, _unset)
          ? this.accentColorHex
          : accentColorHex as String?,
      emoji: identical(emoji, _unset) ? this.emoji : emoji as String?,
      fontSize:
          identical(fontSize, _unset) ? this.fontSize : fontSize as double?,
      borderRadius: identical(borderRadius, _unset)
          ? this.borderRadius
          : borderRadius as double?,
      widthTier: identical(widthTier, _unset)
          ? this.widthTier
          : widthTier as NodeWidthTier?,
      edgeStyle: identical(edgeStyle, _unset)
          ? this.edgeStyle
          : edgeStyle as EdgeStyle?,
      shape: identical(shape, _unset) ? this.shape : shape as NodeShape?,
      fillMode:
          identical(fillMode, _unset) ? this.fillMode : fillMode as NodeFillMode?,
      fillColorHex: identical(fillColorHex, _unset)
          ? this.fillColorHex
          : fillColorHex as String?,
      borderStyle: identical(borderStyle, _unset)
          ? this.borderStyle
          : borderStyle as NodeBorderStyle?,
      borderColorHex: identical(borderColorHex, _unset)
          ? this.borderColorHex
          : borderColorHex as String?,
      borderWidth: identical(borderWidth, _unset)
          ? this.borderWidth
          : borderWidth as NodeLineWeight?,
      fixedWidth: identical(fixedWidth, _unset)
          ? this.fixedWidth
          : fixedWidth as double?,
      fontWeightName: identical(fontWeightName, _unset)
          ? this.fontWeightName
          : fontWeightName as String?,
      textColorHex: identical(textColorHex, _unset)
          ? this.textColorHex
          : textColorHex as String?,
      textAlign: identical(textAlign, _unset)
          ? this.textAlign
          : textAlign as NodeTextAlign?,
      branchEndpoint: identical(branchEndpoint, _unset)
          ? this.branchEndpoint
          : branchEndpoint as BranchEndpointStyle?,
      branchLineWeight: identical(branchLineWeight, _unset)
          ? this.branchLineWeight
          : branchLineWeight as NodeLineWeight?,
      branchTapered: identical(branchTapered, _unset)
          ? this.branchTapered
          : branchTapered as bool?,
      branchColorHex: identical(branchColorHex, _unset)
          ? this.branchColorHex
          : branchColorHex as String?,
      numberingStyle: identical(numberingStyle, _unset)
          ? this.numberingStyle
          : numberingStyle as NodeNumberingStyle?,
      branchColorSlot: identical(branchColorSlot, _unset)
          ? this.branchColorSlot
          : branchColorSlot as int?,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (variant != null) map['variant'] = variant!.name;
    if (accentColorHex != null) map['accentColorHex'] = accentColorHex;
    if (emoji != null) map['emoji'] = emoji;
    if (fontSize != null) map['fontSize'] = fontSize;
    if (borderRadius != null) map['borderRadius'] = borderRadius;
    if (widthTier != null) map['widthTier'] = widthTier!.name;
    if (edgeStyle != null) map['edgeStyle'] = edgeStyle!.name;
    if (shape != null) map['shape'] = shape!.name;
    if (fillMode != null) map['fillMode'] = fillMode!.name;
    if (fillColorHex != null) map['fillColorHex'] = fillColorHex;
    if (borderStyle != null) map['borderStyle'] = borderStyle!.name;
    if (borderColorHex != null) map['borderColorHex'] = borderColorHex;
    if (borderWidth != null) map['borderWidth'] = borderWidth!.name;
    if (fixedWidth != null) map['fixedWidth'] = fixedWidth;
    if (fontWeightName != null) map['fontWeightName'] = fontWeightName;
    if (textColorHex != null) map['textColorHex'] = textColorHex;
    if (textAlign != null) map['textAlign'] = textAlign!.name;
    if (branchEndpoint != null) map['branchEndpoint'] = branchEndpoint!.name;
    if (branchLineWeight != null) {
      map['branchLineWeight'] = branchLineWeight!.name;
    }
    if (branchTapered != null) map['branchTapered'] = branchTapered;
    if (branchColorHex != null) map['branchColorHex'] = branchColorHex;
    if (numberingStyle != null) map['numberingStyle'] = numberingStyle!.name;
    if (branchColorSlot != null) map['branchColorSlot'] = branchColorSlot;
    return map;
  }

  factory NodeStyle.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return const NodeStyle();
    return NodeStyle(
      variant: _parseEnum(NodeCardVariant.values, json['variant']),
      accentColorHex: json['accentColorHex'] as String?,
      emoji: json['emoji'] as String?,
      fontSize: (json['fontSize'] as num?)?.toDouble(),
      borderRadius: (json['borderRadius'] as num?)?.toDouble(),
      widthTier: _parseEnum(NodeWidthTier.values, json['widthTier']),
      edgeStyle: _parseEnum(EdgeStyle.values, json['edgeStyle']),
      shape: _parseEnum(NodeShape.values, json['shape']),
      fillMode: _parseEnum(NodeFillMode.values, json['fillMode']),
      fillColorHex: json['fillColorHex'] as String?,
      borderStyle: _parseEnum(NodeBorderStyle.values, json['borderStyle']),
      borderColorHex: json['borderColorHex'] as String?,
      borderWidth: _parseEnum(NodeLineWeight.values, json['borderWidth']),
      fixedWidth: (json['fixedWidth'] as num?)?.toDouble(),
      fontWeightName: json['fontWeightName'] as String?,
      textColorHex: json['textColorHex'] as String?,
      textAlign: _parseEnum(NodeTextAlign.values, json['textAlign']),
      branchEndpoint:
          _parseEnum(BranchEndpointStyle.values, json['branchEndpoint']),
      branchLineWeight:
          _parseEnum(NodeLineWeight.values, json['branchLineWeight']),
      branchTapered: json['branchTapered'] as bool?,
      branchColorHex: json['branchColorHex'] as String?,
      numberingStyle:
          _parseEnum(NodeNumberingStyle.values, json['numberingStyle']),
      branchColorSlot: (json['branchColorSlot'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NodeStyle &&
          variant == other.variant &&
          accentColorHex == other.accentColorHex &&
          emoji == other.emoji &&
          fontSize == other.fontSize &&
          borderRadius == other.borderRadius &&
          widthTier == other.widthTier &&
          edgeStyle == other.edgeStyle &&
          shape == other.shape &&
          fillMode == other.fillMode &&
          fillColorHex == other.fillColorHex &&
          borderStyle == other.borderStyle &&
          borderColorHex == other.borderColorHex &&
          borderWidth == other.borderWidth &&
          fixedWidth == other.fixedWidth &&
          fontWeightName == other.fontWeightName &&
          textColorHex == other.textColorHex &&
          textAlign == other.textAlign &&
          branchEndpoint == other.branchEndpoint &&
          branchLineWeight == other.branchLineWeight &&
          branchTapered == other.branchTapered &&
          branchColorHex == other.branchColorHex &&
          numberingStyle == other.numberingStyle &&
          branchColorSlot == other.branchColorSlot;

  @override
  int get hashCode => Object.hashAll(<Object?>[
        variant,
        accentColorHex,
        emoji,
        fontSize,
        borderRadius,
        widthTier,
        edgeStyle,
        shape,
        fillMode,
        fillColorHex,
        borderStyle,
        borderColorHex,
        borderWidth,
        fixedWidth,
        fontWeightName,
        textColorHex,
        textAlign,
        branchEndpoint,
        branchLineWeight,
        branchTapered,
        branchColorHex,
        numberingStyle,
        branchColorSlot,
      ]);
}

/// 本地文件引用（预留给阶段二；Web 端降级展示 name 与 webFallbackUrl）。
class AttachmentRef {
  const AttachmentRef({
    required this.id,
    required this.name,
    this.localPath,
    this.webFallbackUrl,
    this.mimeType,
  });

  final String id;
  final String name;
  final String? localPath;
  final String? webFallbackUrl;
  final String? mimeType;

  AttachmentRef copyWith({
    String? id,
    String? name,
    Object? localPath = _unset,
    Object? webFallbackUrl = _unset,
    Object? mimeType = _unset,
  }) {
    return AttachmentRef(
      id: id ?? this.id,
      name: name ?? this.name,
      localPath:
          identical(localPath, _unset) ? this.localPath : localPath as String?,
      webFallbackUrl: identical(webFallbackUrl, _unset)
          ? this.webFallbackUrl
          : webFallbackUrl as String?,
      mimeType:
          identical(mimeType, _unset) ? this.mimeType : mimeType as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      if (localPath != null) 'localPath': localPath,
      if (webFallbackUrl != null) 'webFallbackUrl': webFallbackUrl,
      if (mimeType != null) 'mimeType': mimeType,
    };
  }

  factory AttachmentRef.fromJson(Map<String, dynamic> json) {
    return AttachmentRef(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名文件',
      localPath: json['localPath'] as String?,
      webFallbackUrl: json['webFallbackUrl'] as String?,
      mimeType: json['mimeType'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AttachmentRef &&
          id == other.id &&
          name == other.name &&
          localPath == other.localPath &&
          webFallbackUrl == other.webFallbackUrl &&
          mimeType == other.mimeType;

  @override
  int get hashCode => Object.hash(id, name, localPath, webFallbackUrl, mimeType);
}

/// 外部 AI Harness 的单条执行待办（预留给阶段二）。
class HarnessTodoItem {
  const HarnessTodoItem({
    required this.id,
    required this.title,
    this.isDone = false,
    this.status,
  });

  final String id;
  final String title;
  final bool isDone;
  final String? status;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'isDone': isDone,
      if (status != null) 'status': status,
    };
  }

  factory HarnessTodoItem.fromJson(Map<String, dynamic> json) {
    return HarnessTodoItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      isDone: json['isDone'] as bool? ?? false,
      status: json['status'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HarnessTodoItem &&
          id == other.id &&
          title == other.title &&
          isDone == other.isDone &&
          status == other.status;

  @override
  int get hashCode => Object.hash(id, title, isDone, status);
}

/// 绑定到节点的外部 AI Harness 会话快照（阶段二实时联动）。
class HarnessBinding {
  const HarnessBinding({
    required this.harnessName,
    required this.sessionId,
    this.sessionTitle,
    this.status = 'idle',
    this.summary,
    this.workspacePath,
    this.resumeCommand,
    this.todos = const <HarnessTodoItem>[],
    required this.updatedAt,
  });

  final String harnessName;
  final String sessionId;

  /// 本地对话标题（供胶囊与详情页直观识别是哪段对话）。
  final String? sessionTitle;

  /// 常见状态：`running` / `waiting` / `done` / `error` / `idle`。
  final String status;
  final String? summary;
  final String? workspacePath;
  final String? resumeCommand;
  final List<HarnessTodoItem> todos;
  final DateTime updatedAt;

  int get totalTodoCount => todos.length;
  int get doneTodoCount =>
      todos.where((t) => t.isDone || t.status == 'done').length;
  bool get isActive => status == 'running' || status == 'waiting';

  String get shortSessionId {
    final trimmed = sessionId.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.length <= 10 ? trimmed : '${trimmed.substring(0, 10)}…';
  }

  /// 优先返回人类可读的对话标题，未提供时回退为 `#短会话ID`。
  String get displaySessionLabel {
    final title = sessionTitle?.trim() ?? '';
    if (title.isNotEmpty) return title;
    final shortId = shortSessionId;
    return shortId.isEmpty ? '' : '#$shortId';
  }

  HarnessBinding copyWith({
    String? harnessName,
    String? sessionId,
    Object? sessionTitle = _unset,
    String? status,
    Object? summary = _unset,
    Object? workspacePath = _unset,
    Object? resumeCommand = _unset,
    List<HarnessTodoItem>? todos,
    DateTime? updatedAt,
  }) {
    return HarnessBinding(
      harnessName: harnessName ?? this.harnessName,
      sessionId: sessionId ?? this.sessionId,
      sessionTitle: identical(sessionTitle, _unset)
          ? this.sessionTitle
          : sessionTitle as String?,
      status: status ?? this.status,
      summary:
          identical(summary, _unset) ? this.summary : summary as String?,
      workspacePath: identical(workspacePath, _unset)
          ? this.workspacePath
          : workspacePath as String?,
      resumeCommand: identical(resumeCommand, _unset)
          ? this.resumeCommand
          : resumeCommand as String?,
      todos: todos ?? this.todos,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'harnessName': harnessName,
      'sessionId': sessionId,
      if (sessionTitle != null && sessionTitle!.trim().isNotEmpty)
        'sessionTitle': sessionTitle,
      'status': status,
      if (summary != null) 'summary': summary,
      if (workspacePath != null) 'workspacePath': workspacePath,
      if (resumeCommand != null) 'resumeCommand': resumeCommand,
      'todos': todos.map((e) => e.toJson()).toList(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory HarnessBinding.fromJson(Map<String, dynamic> json) {
    final rawTodos = json['todos'] as List<dynamic>? ?? const <dynamic>[];
    return HarnessBinding(
      harnessName: json['harnessName'] as String? ?? 'Unknown',
      sessionId: json['sessionId'] as String? ?? '',
      sessionTitle: json['sessionTitle'] as String?,
      status: json['status'] as String? ?? 'idle',
      summary: json['summary'] as String?,
      workspacePath: json['workspacePath'] as String?,
      resumeCommand: json['resumeCommand'] as String?,
      todos: rawTodos
          .whereType<Map<String, dynamic>>()
          .map(HarnessTodoItem.fromJson)
          .toList(),
      updatedAt: _parseDateTime(json['updatedAt']),
    );
  }
}

/// 子任务完成进度汇总。
class TaskProgress {
  const TaskProgress({required this.done, required this.total});

  final int done;
  final int total;

  static const TaskProgress empty = TaskProgress(done: 0, total: 0);

  bool get hasTasks => total > 0;
  double get ratio => total == 0 ? 0 : done / total;
  bool get isComplete => total > 0 && done == total;
}

/// 扁平化思维导图节点卡片（核心数据模型）。
///
/// 采用 `parentId` + 有序 `childrenIds` 记录树关系，避免深层嵌套 JSON，
/// 便于拖拽改父节点、防循环校验、撤销重做以及后续 GitHub 同步对比冲突。
class MindNode {
  MindNode({
    required this.id,
    this.parentId,
    List<String> childrenIds = const <String>[],
    required this.title,
    this.kind = NodeKind.topic,
    this.payload,
    this.isContentCollapsed = false,
    this.isTask = false,
    this.isDone = false,
    this.dueDate,
    this.note = '',
    this.isNoteExpanded = false,
    this.isCollapsed = false,
    this.freePosition,
    this.branchSide,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.style = const NodeStyle(),
    this.isDeliverable = false,
    List<String> tags = const <String>[],
    this.priority,
    Map<String, String> customProps = const <String, String>{},
    List<AttachmentRef> attachments = const <AttachmentRef>[],
    this.harness,
  })  : childrenIds = List<String>.unmodifiable(childrenIds),
        tags = List<String>.unmodifiable(_normalizeTags(tags)),
        customProps = Map<String, String>.unmodifiable(customProps),
        attachments = List<AttachmentRef>.unmodifiable(attachments),
        createdAt = (createdAt ?? DateTime.now()).toUtc(),
        updatedAt = (updatedAt ?? createdAt ?? DateTime.now()).toUtc();

  final String id;
  final String? parentId;
  final List<String> childrenIds;

  final String title;

  /// 节点内容类型（普通主题 / 图片 / 文件 / 清单 / 代码 / 书签 / 指标 / 标注）。
  final NodeKind kind;

  /// 富内容节点的结构化载荷（普通主题节点为 null）。
  final NodePayload? payload;

  /// 富内容节点自身的内容是否已收起收纳为紧凑单行（与 `isCollapsed` 子分支折叠互相独立）。
  final bool isContentCollapsed;

  final bool isTask;
  final bool isDone;

  /// ISO 日期字符串 `YYYY-MM-DD`，为空表示未设置截止日期。
  final String? dueDate;

  /// Markdown / 纯文本备注，也会作为后续 AI 的上下文来源。
  final String note;

  /// 是否在画布节点卡片内就地展开显示 Markdown 备注。
  final bool isNoteExpanded;
  final bool isCollapsed;

  /// 自由拖动后相对于父节点左上角的坐标偏移（根节点相对画布原点）；为空表示由自动排版接管。
  final Offset? freePosition;

  /// 自动排版下用户手动指定的分支侧向（`-1` 左侧，`1` 右侧，`null` 由自动排版均衡分配）。
  final int? branchSide;

  final DateTime createdAt;
  final DateTime updatedAt;

  // ── 为阶段二/三预留的扩展字段 ──
  final NodeStyle style;
  final bool isDeliverable;
  final List<String> tags;
  final NodePriority? priority;
  final Map<String, String> customProps;
  final List<AttachmentRef> attachments;
  final HarnessBinding? harness;

  bool get isRoot => parentId == null;
  bool get hasChildren => childrenIds.isNotEmpty;
  bool get hasNote => note.trim().isNotEmpty;
  bool get hasTags => tags.isNotEmpty;
  bool get hasTagsOrPriority => tags.isNotEmpty || priority != null;
  bool get isFreePositioned => freePosition != null;
  /// 是否为画布上的独立自由主题（无线条，可独立生发分支，也支持随时连接到任意上一级节点）。
  bool get isFloating => !isRoot && style.edgeStyle == EdgeStyle.none;
  bool get supportsContentCollapse => kind.supportsContentCollapse;

  MindNode copyWith({
    String? id,
    Object? parentId = _unset,
    List<String>? childrenIds,
    String? title,
    NodeKind? kind,
    Object? payload = _unset,
    bool? isContentCollapsed,
    bool? isTask,
    bool? isDone,
    Object? dueDate = _unset,
    String? note,
    bool? isNoteExpanded,
    bool? isCollapsed,
    Object? freePosition = _unset,
    Object? branchSide = _unset,
    DateTime? createdAt,
    DateTime? updatedAt,
    NodeStyle? style,
    bool? isDeliverable,
    List<String>? tags,
    Object? priority = _unset,
    Map<String, String>? customProps,
    List<AttachmentRef>? attachments,
    Object? harness = _unset,
  }) {
    return MindNode(
      id: id ?? this.id,
      parentId:
          identical(parentId, _unset) ? this.parentId : parentId as String?,
      childrenIds: childrenIds ?? this.childrenIds,
      title: title ?? this.title,
      kind: kind ?? this.kind,
      payload: identical(payload, _unset)
          ? this.payload
          : payload as NodePayload?,
      isContentCollapsed: isContentCollapsed ?? this.isContentCollapsed,
      isTask: isTask ?? this.isTask,
      isDone: isDone ?? this.isDone,
      dueDate: identical(dueDate, _unset) ? this.dueDate : dueDate as String?,
      note: note ?? this.note,
      isNoteExpanded: isNoteExpanded ?? this.isNoteExpanded,
      isCollapsed: isCollapsed ?? this.isCollapsed,
      freePosition: identical(freePosition, _unset)
          ? this.freePosition
          : freePosition as Offset?,
      branchSide: identical(branchSide, _unset)
          ? this.branchSide
          : branchSide as int?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      style: style ?? this.style,
      isDeliverable: isDeliverable ?? this.isDeliverable,
      tags: tags ?? this.tags,
      priority: identical(priority, _unset)
          ? this.priority
          : priority as NodePriority?,
      customProps: customProps ?? this.customProps,
      attachments: attachments ?? this.attachments,
      harness: identical(harness, _unset)
          ? this.harness
          : harness as HarnessBinding?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'parentId': parentId,
      'childrenIds': childrenIds,
      'title': title,
      if (kind != NodeKind.topic) 'kind': kind.name,
      if (payload != null) 'payload': payload!.toJson(),
      if (isContentCollapsed) 'isContentCollapsed': true,
      'isTask': isTask,
      'isDone': isDone,
      'dueDate': dueDate,
      'note': note,
      if (isNoteExpanded) 'isNoteExpanded': true,
      'isCollapsed': isCollapsed,
      'freePosition': freePosition == null
          ? null
          : <String, double>{'dx': freePosition!.dx, 'dy': freePosition!.dy},
      if (branchSide != null) 'branchSide': branchSide,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'style': style.toJson(),
      'isDeliverable': isDeliverable,
      if (tags.isNotEmpty) 'tags': tags,
      if (priority != null) 'priority': priority!.name,
      'customProps': customProps,
      'attachments': attachments.map((e) => e.toJson()).toList(),
      'harness': harness?.toJson(),
    };
  }

  factory MindNode.fromJson(Map<String, dynamic> json) {
    final rawChildren =
        json['childrenIds'] as List<dynamic>? ?? const <dynamic>[];
    final rawPos = (json['freePosition'] ?? json['freeOffset'])
        as Map<String, dynamic>?;
    final rawTags = json['tags'] as List<dynamic>? ?? const <dynamic>[];
    final rawCustomProps =
        json['customProps'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final rawAttachments =
        json['attachments'] as List<dynamic>? ?? const <dynamic>[];
    final rawHarness = json['harness'] as Map<String, dynamic>?;
    final rawPayload = json['payload'] as Map<String, dynamic>?;

    return MindNode(
      id: json['id'] as String,
      parentId: json['parentId'] as String?,
      childrenIds: rawChildren.whereType<String>().toList(),
      title: json['title'] as String? ?? '未命名节点',
      kind: _parseEnum(NodeKind.values, json['kind']) ?? NodeKind.topic,
      payload: rawPayload == null ? null : NodePayload.fromJson(rawPayload),
      isContentCollapsed: json['isContentCollapsed'] as bool? ?? false,
      isTask: json['isTask'] as bool? ?? false,
      isDone: json['isDone'] as bool? ?? false,
      dueDate: json['dueDate'] as String?,
      note: json['note'] as String? ?? '',
      isNoteExpanded: json['isNoteExpanded'] as bool? ?? false,
      isCollapsed: json['isCollapsed'] as bool? ?? false,
      freePosition: rawPos == null
          ? null
          : Offset(
              (rawPos['dx'] as num?)?.toDouble() ?? 0,
              (rawPos['dy'] as num?)?.toDouble() ?? 0,
            ),
      branchSide: switch ((json['branchSide'] as num?)?.toInt()) {
        final int v when v < 0 => -1,
        final int v when v > 0 => 1,
        _ => null,
      },
      createdAt: _parseDateTime(json['createdAt']),
      updatedAt: _parseDateTime(json['updatedAt']),
      style: NodeStyle.fromJson(json['style'] as Map<String, dynamic>?),
      isDeliverable: json['isDeliverable'] as bool? ?? false,
      tags: rawTags.whereType<String>().toList(),
      priority: _parseEnum(NodePriority.values, json['priority']),
      customProps: rawCustomProps.map(
        (key, value) => MapEntry(key, value?.toString() ?? ''),
      ),
      attachments: rawAttachments
          .whereType<Map<String, dynamic>>()
          .map(AttachmentRef.fromJson)
          .toList(),
      harness: rawHarness == null ? null : HarnessBinding.fromJson(rawHarness),
    );
  }
}

List<String> _normalizeTags(Iterable<String> raw) {
  final out = <String>[];
  final seen = <String>{};
  for (final item in raw) {
    final trimmed = item.trim();
    if (trimmed.isEmpty) continue;
    final key = trimmed.toLowerCase();
    if (seen.add(key)) {
      out.add(trimmed);
    }
  }
  return out;
}

T? _parseEnum<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String) return null;
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return null;
}

DateTime _parseDateTime(Object? raw) {
  if (raw is String) {
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return parsed.toUtc();
  }
  return DateTime.now().toUtc();
}
