import '../models/mind_node.dart';
import 'harness_bridge_service.dart';

HarnessBridgeService createPlatformHarnessBridgeService() =>
    WebHarnessBridgeService();

/// Web 端优雅降级实现：无法启动本地 MCP 服务，只读展示桌面端同步来的 Harness 快照。
class WebHarnessBridgeService implements HarnessBridgeService {
  @override
  bool get supportsLocalServer => false;

  @override
  bool get supportsJumpBack => false;

  @override
  HarnessServerState get state => HarnessServerState.unsupported;

  @override
  int get activePort => HarnessBridgeService.defaultPort;

  @override
  String? get lastError => null;

  @override
  String? get authToken => null;

  @override
  String? get runtimeDescriptorPath => null;

  @override
  String get baseUrl => 'http://127.0.0.1:$activePort';

  @override
  String get mcpEndpointUrl => '$baseUrl/mcp';

  @override
  String get hookBaseUrl => '$baseUrl/api/hook';

  @override
  Future<void> start({
    required int port,
    required HarnessBridgeCallbacks callbacks,
  }) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<HarnessJumpResult> jumpBackToSession(HarnessBinding binding) async {
    return const HarnessJumpResult(
      success: false,
      message: '网页端仅展示同步的只读快照，请在桌面端点击跳转回外部 AI 现场',
    );
  }

  @override
  Future<HarnessJumpResult> openWorkspaceFolder(String workspacePath) async {
    return const HarnessJumpResult(
      success: false,
      message: '网页端无法打开本机工作目录，请在桌面端操作',
    );
  }

  @override
  void publishEvent(Map<String, dynamic> event) {}
}
