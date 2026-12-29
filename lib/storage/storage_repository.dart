import '../models/mind_map_project.dart';
import '../models/node_chat.dart';
import '../models/project_index.dart';
import '../models/saved_deliverable_report.dart';

/// 档案室抽象接口：画布和控制器只面对它，不关心底层是桌面文件还是网页存储。
abstract class ProjectStorageRepository {
  Future<ProjectIndex> loadIndex();

  Future<void> saveIndex(ProjectIndex index);

  Future<MindMapProject?> loadProject(String projectId);

  Future<void> saveProject(MindMapProject project);

  Future<void> deleteProject(String projectId);

  Future<NodeChatHistory?> loadNodeChat(String nodeId);

  Future<void> saveNodeChat(NodeChatHistory history);

  Future<void> deleteNodeChat(String chatKey);

  Future<void> deleteProjectChats(String projectId, Iterable<String> nodeIds);

  Future<List<SavedDeliverableReport>> loadReportHistory();

  Future<void> saveReportHistory(SavedDeliverableReport report);

  Future<void> deleteReportHistory(String reportId);

  /// 给界面提示用的人话说明（例如本机保存路径或浏览器本地存储）。
  Future<String> getStorageDescription();
}

/// 可选轻量存在性校验接口：在不完整反序列化项目 JSON 的前提下判断本地项目是否存在。
abstract class ProjectExistenceStorage {
  Future<bool> projectExists(String projectId);
}

extension ProjectStorageExistence on ProjectStorageRepository {
  /// 轻量检查本地是否存在指定项目；若底层实现支持 [ProjectExistenceStorage] 则避免读取并反序列化完整 JSON。
  Future<bool> hasLocalProject(String projectId) async {
    final Object self = this;
    if (self is ProjectExistenceStorage) {
      return self.projectExists(projectId);
    }
    return (await loadProject(projectId)) != null;
  }
}
