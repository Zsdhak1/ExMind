import 'dart:convert';

/// GitHub 云端同步审计事件类型。
enum SyncAuditAction {
  autoPullFastForward,
  manualPull,
  autoPush,
  manualPush,
  forcePush,
  shaReconciled,
  conflictDetected,
  conflictResolvedRemote,
  conflictResolvedLocal,
  conflictResolvedKeepBoth,
  conflictResolvedSelectiveMerge,
  pushFailed,
  pullFailed,
}

/// 单条云端同步与冲突处置审计日志（仅存于本机 SharedPreferences）。
class SyncAuditEntry {
  const SyncAuditEntry({
    required this.id,
    required this.timestamp,
    required this.action,
    required this.summary,
    this.projectId,
    this.projectName,
    this.detail,
    this.localShaBefore,
    this.remoteSha,
    this.diffSummary,
  });

  final String id;
  final DateTime timestamp;
  final SyncAuditAction action;
  final String? projectId;
  final String? projectName;
  final String summary;
  final String? detail;
  final String? localShaBefore;
  final String? remoteSha;
  final String? diffSummary;

  bool get isProblem =>
      action == SyncAuditAction.conflictDetected ||
      action == SyncAuditAction.pushFailed ||
      action == SyncAuditAction.pullFailed;

  String get actionLabel => switch (action) {
        SyncAuditAction.autoPullFastForward => '自动快进拉取',
        SyncAuditAction.manualPull => '手动拉取',
        SyncAuditAction.autoPush => '自动推送',
        SyncAuditAction.manualPush => '手动推送',
        SyncAuditAction.forcePush => '强制覆盖云端',
        SyncAuditAction.shaReconciled => '版本号自动校准',
        SyncAuditAction.conflictDetected => '检测到冲突',
        SyncAuditAction.conflictResolvedRemote => '解决：采用云端',
        SyncAuditAction.conflictResolvedLocal => '解决：覆盖云端',
        SyncAuditAction.conflictResolvedKeepBoth => '解决：保留两份',
        SyncAuditAction.conflictResolvedSelectiveMerge => '解决：按节点合并',
        SyncAuditAction.pushFailed => '推送失败',
        SyncAuditAction.pullFailed => '拉取失败',
      };

  static String shortSha(String? sha) {
    if (sha == null || sha.trim().isEmpty) return '无';
    final clean = sha.trim();
    return clean.length <= 7 ? clean : clean.substring(0, 7);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'timestamp': timestamp.toUtc().toIso8601String(),
        'action': action.name,
        if (projectId != null) 'projectId': projectId,
        if (projectName != null) 'projectName': projectName,
        'summary': summary,
        if (detail != null) 'detail': detail,
        if (localShaBefore != null) 'localShaBefore': localShaBefore,
        if (remoteSha != null) 'remoteSha': remoteSha,
        if (diffSummary != null) 'diffSummary': diffSummary,
      };

  static SyncAuditEntry? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = map['id']?.toString().trim() ?? '';
    final summary = map['summary']?.toString().trim() ?? '';
    final ts = DateTime.tryParse(map['timestamp']?.toString() ?? '');
    if (id.isEmpty || summary.isEmpty || ts == null) return null;

    final rawAction = map['action']?.toString() ?? '';
    final action = SyncAuditAction.values.firstWhere(
      (e) => e.name == rawAction,
      orElse: () => SyncAuditAction.manualPush,
    );

    String? optStr(String key) {
      final v = map[key]?.toString().trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    return SyncAuditEntry(
      id: id,
      timestamp: ts.toLocal(),
      action: action,
      projectId: optStr('projectId'),
      projectName: optStr('projectName'),
      summary: summary,
      detail: optStr('detail'),
      localShaBefore: optStr('localShaBefore'),
      remoteSha: optStr('remoteSha'),
      diffSummary: optStr('diffSummary'),
    );
  }

  static String encodeList(List<SyncAuditEntry> items) {
    return jsonEncode(items.map((e) => e.toJson()).toList(growable: false));
  }

  static List<SyncAuditEntry> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <SyncAuditEntry>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <SyncAuditEntry>[];
      final out = <SyncAuditEntry>[];
      for (final item in decoded) {
        final parsed = fromJson(item);
        if (parsed != null) out.add(parsed);
      }
      return List<SyncAuditEntry>.unmodifiable(out);
    } catch (_) {
      return const <SyncAuditEntry>[];
    }
  }
}
