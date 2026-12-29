/// 已保存的周期复盘 / 交付物汇总报告记录（持久化于本地文件或浏览器存储）。
class SavedDeliverableReport {
  const SavedDeliverableReport({
    required this.id,
    required this.title,
    required this.styleLabel,
    required this.dateRangeLabel,
    required this.sourceCount,
    required this.markdown,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String styleLabel;
  final String dateRangeLabel;
  final int sourceCount;
  final String markdown;
  final DateTime createdAt;

  SavedDeliverableReport copyWith({
    String? id,
    String? title,
    String? styleLabel,
    String? dateRangeLabel,
    int? sourceCount,
    String? markdown,
    DateTime? createdAt,
  }) {
    return SavedDeliverableReport(
      id: id ?? this.id,
      title: title ?? this.title,
      styleLabel: styleLabel ?? this.styleLabel,
      dateRangeLabel: dateRangeLabel ?? this.dateRangeLabel,
      sourceCount: sourceCount ?? this.sourceCount,
      markdown: markdown ?? this.markdown,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'styleLabel': styleLabel,
      'dateRangeLabel': dateRangeLabel,
      'sourceCount': sourceCount,
      'markdown': markdown,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }

  factory SavedDeliverableReport.fromJson(Map<String, dynamic> json) {
    final rawCreatedAt = json['createdAt'] as String?;
    return SavedDeliverableReport(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '未命名报告',
      styleLabel: json['styleLabel'] as String? ?? '离线 Markdown',
      dateRangeLabel: json['dateRangeLabel'] as String? ?? '全部时间',
      sourceCount: (json['sourceCount'] as num?)?.toInt() ?? 0,
      markdown: json['markdown'] as String? ?? '',
      createdAt: rawCreatedAt != null
          ? (DateTime.tryParse(rawCreatedAt) ?? DateTime.now().toUtc())
          : DateTime.now().toUtc(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SavedDeliverableReport &&
          id == other.id &&
          title == other.title &&
          styleLabel == other.styleLabel &&
          dateRangeLabel == other.dateRangeLabel &&
          sourceCount == other.sourceCount &&
          markdown == other.markdown &&
          createdAt == other.createdAt;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        styleLabel,
        dateRangeLabel,
        sourceCount,
        markdown,
        createdAt,
      );
}
