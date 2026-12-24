import '../models/mind_map_project.dart';
import '../models/node_chat.dart';
import '../models/project_index.dart';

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

  /// 给界面提示用的人话说明（例如本机保存路径或浏览器本地存储）。
  Future<String> getStorageDescription();
}
