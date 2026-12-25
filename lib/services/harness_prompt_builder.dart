/// 本地 AI Harness 客户端类型枚举。
enum HarnessClientKind {
  universal(
    label: '通用本地 Agent',
    shortLabel: '通用 Agent',
    description: '自动识别当前客户端类型并写入 ExMind 本地 MCP 配置，兼容各类 Agent / IDE。',
    configTargetHint: '自动探测客户端 MCP 配置文件或命令行',
  ),
  antigravity(
    label: 'Antigravity',
    shortLabel: 'Antigravity',
    description: '写入 Antigravity MCP 配置并接入 ExMind 本机 Streamable HTTP 服务。',
    configTargetHint: '~/.gemini/antigravity/mcp_config.json',
  ),
  claudeCode(
    label: 'Claude Code',
    shortLabel: 'Claude Code',
    description: '通过 claude mcp add 命令或 ~/.claude.json 自动注册 ExMind HTTP MCP。',
    configTargetHint: 'claude mcp add / ~/.claude.json',
  ),
  codex(
    label: 'Codex CLI',
    shortLabel: 'Codex',
    description: '在 ~/.codex/config.toml 中写入 [mcp_servers.exmind] 配置项。',
    configTargetHint: '~/.codex/config.toml',
  ),
  cursor(
    label: 'Cursor / Windsurf',
    shortLabel: 'Cursor',
    description: '更新项目级 .cursor/mcp.json 或用户全局 ~/.cursor/mcp.json。',
    configTargetHint: '.cursor/mcp.json 或 ~/.cursor/mcp.json',
  );

  const HarnessClientKind({
    required this.label,
    required this.shortLabel,
    required this.description,
    required this.configTargetHint,
  });

  final String label;
  final String shortLabel;
  final String description;
  final String configTargetHint;
}

/// 常用 OpenAI 兼容 AI 服务商一键预设。
class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.defaultModel,
    required this.needsApiKey,
    required this.hint,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String defaultModel;
  final bool needsApiKey;
  final String hint;

  /// 与历史命名保持兼容的别名。
  bool get requiresApiKey => needsApiKey;

  static const List<AiProviderPreset> presets = <AiProviderPreset>[
    AiProviderPreset(
      id: 'deepseek',
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1',
      defaultModel: 'deepseek-chat',
      needsApiKey: true,
      hint: '高性价比且中文结构拆解表现优秀，填入 DeepSeek API Key 即可开始使用。',
    ),
    AiProviderPreset(
      id: 'openai',
      name: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      defaultModel: 'gpt-4o-mini',
      needsApiKey: true,
      hint: '官方 OpenAI 兼容接口，默认推荐轻量快速的 gpt-4o-mini。',
    ),
    AiProviderPreset(
      id: 'siliconflow',
      name: '硅基流动',
      baseUrl: 'https://api.siliconflow.cn/v1',
      defaultModel: 'deepseek-ai/DeepSeek-V3',
      needsApiKey: true,
      hint: '国内直连低延迟，支持一键切换 DeepSeek / Qwen 等开源旗舰模型。',
    ),
    AiProviderPreset(
      id: 'dashscope',
      name: '通义千问',
      baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      defaultModel: 'qwen-plus',
      needsApiKey: true,
      hint: '阿里云百炼 DashScope OpenAI 兼容模式，默认推荐均衡的 qwen-plus。',
    ),
    AiProviderPreset(
      id: 'ollama',
      name: '本地 Ollama',
      baseUrl: 'http://127.0.0.1:11434/v1',
      defaultModel: 'qwen2.5:7b',
      needsApiKey: false,
      hint: '本机离线推理，无需填写 API Key；使用前请确认本地 Ollama 服务已启动。',
    ),
  ];

  /// 根据当前填写的 Base URL 匹配对应的内置预设（忽略大小写与末尾斜杠）。
  static AiProviderPreset? matchByBaseUrl(String baseUrl) {
    final normalized = _normalizeUrl(baseUrl);
    if (normalized.isEmpty) return null;
    for (final preset in presets) {
      if (_normalizeUrl(preset.baseUrl) == normalized) {
        return preset;
      }
    }
    return null;
  }

  static String _normalizeUrl(String url) =>
      url.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');
}

/// 生成「复制发给本地 AI Agent 即可自动接入 ExMind MCP / Hook」的自举配置提示词。
class HarnessPromptBuilder {
  const HarnessPromptBuilder._();

  /// 构建针对指定客户端的完整中文自接入提示词。
  static String buildSelfSetupPrompt({
    required HarnessClientKind client,
    required String mcpEndpointUrl,
    required String hookBaseUrl,
    required int mcpPort,
    String? activeProjectName,
  }) {
    final cleanMcpUrl = mcpEndpointUrl.trim();
    final cleanHookUrl = hookBaseUrl.trim();
    final healthUrl = _deriveHealthUrl(cleanMcpUrl, mcpPort);
    final cleanProject = activeProjectName?.trim();
    final hasProject = cleanProject != null && cleanProject.isNotEmpty;

    final buffer = StringBuffer()
      ..writeln('请帮我把当前本地 AI 工具（${client.label}）自动接入本机运行的 ExMind 思维导图本地 MCP 服务，并完成连通验证。')
      ..writeln()
      ..writeln('## ExMind 本机服务信息')
      ..writeln('- 本地端口：`127.0.0.1:$mcpPort`（仅本机回环访问，无需外网与鉴权）')
      ..writeln('- Streamable HTTP MCP 端点：`$cleanMcpUrl`')
      ..writeln('- 健康检查地址：`$healthUrl`')
      ..writeln('- 轻量 REST Hook 基址：`$cleanHookUrl`（兜底上报：`/bind`、`/todos`、`/report`）');

    if (hasProject) {
      buffer.writeln('- 当前活动导图项目：「$cleanProject」');
    }

    buffer
      ..writeln()
      ..writeln('## 请按顺序自动执行以下 4 步')
      ..writeln()
      ..writeln('### 1. 检查 ExMind 本地 MCP 服务是否可达')
      ..writeln(
        '- 先探测 `$healthUrl`（或向 `$cleanMcpUrl` 发送 JSON-RPC `initialize` / `ping` 请求）确认服务在线。',
      )
      ..writeln(
        '- 若端口 `$mcpPort` 无法连接，请明确提示我确认已打开 ExMind 桌面端并在「偏好设置 → 本地 MCP」中开启监听，然后暂停等待我确认，不要伪造成功结果。',
      )
      ..writeln()
      ..writeln('### 2. 自动定位并更新 ${client.label} 的 MCP 配置')
      ..writeln(_buildClientConfigSteps(client, cleanMcpUrl, cleanHookUrl))
      ..writeln()
      ..writeln('### 3. 调用 `list_projects` 验证连通性')
      ..writeln(
        '- 配置写入完成后，立即调用 `exmind` MCP 的 `list_projects` 工具校验连通性（若宿主需要刷新 MCP 列表或重启会话才能加载新服务，请先告知我重启后再执行此步）。',
      )
      ..writeln(
        hasProject
            ? '- 连通后请输出当前活动项目名称（预期包含「$cleanProject」）与顶层节点概览，确认接入无误。'
            : '- 连通后请输出当前活动项目名称与顶层节点概览，确认接入无误。',
      )
      ..writeln()
      ..writeln('### 4. 后续协作遵循 ExMind 三步进度同步协议')
      ..writeln('接入完成后，此后推进研发或项目任务时请主动遵守以下闭环（仅回写精炼待办与一句摘要，不倾倒大段终端日志）：')
      ..writeln(
        '1. **开始任务前**：调用 `list_projects` 定位对应导图节点（若缺少子任务节点可调用 `add_child_nodes` 补建），随即调用 `bind_harness_session` 绑定当前会话（提供人类可读的 `sessionTitle`、`workspacePath` 与初始 `todos`）。',
      )
      ..writeln(
        '2. **推进里程碑时**：每完成关键子步骤或调整方案，主动调用 `update_harness_todos` 刷新待办勾选状态与一句话进展摘要。',
      )
      ..writeln(
        '3. **验证收尾时**：测试通过并完成任务后，必须调用 `report_harness_result`（`status: "done"`、`markNodeDone: true`、`appendToNote: true`）回写最终结论并同步勾选导图节点。',
      );

    return buffer.toString().trimRight();
  }

  static String _deriveHealthUrl(String mcpEndpointUrl, int mcpPort) {
    final uri = Uri.tryParse(mcpEndpointUrl);
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
      final portPart = uri.hasPort ? ':${uri.port}' : '';
      return '${uri.scheme}://${uri.host}$portPart/health';
    }
    return 'http://127.0.0.1:$mcpPort/health';
  }

  static String _buildClientConfigSteps(
    HarnessClientKind client,
    String mcpEndpointUrl,
    String hookBaseUrl,
  ) {
    switch (client) {
      case HarnessClientKind.antigravity:
        return '''
- 定位 Antigravity 的 MCP 配置文件（常见路径如 `~/.gemini/antigravity/mcp_config.json` 或当前环境生效的 Antigravity MCP 配置文件），在保留其他已有 `mcpServers` 项的前提下安全合并 `exmind`：
```json
{
  "mcpServers": {
    "exmind": {
      "type": "streamable-http",
      "url": "$mcpEndpointUrl",
      "serverUrl": "$mcpEndpointUrl"
    }
  }
}
```
- 写入前先检查该文件中其他远程 HTTP MCP 项使用的字段名（如 `serverUrl` 或 `url`），按同构字段格式合并并确保 JSON 合法。''';

      case HarnessClientKind.claudeCode:
        return '''
- 优先直接执行 Claude Code 官方 CLI 命令注册 HTTP MCP：
```bash
claude mcp add --transport http exmind $mcpEndpointUrl
```
  （如需所有项目通用，可追加 `--scope user`。）
- 若当前环境无法直接运行 `claude` CLI，则定位 `~/.claude.json`（或当前工作区 `.mcp.json`），保留已有配置并安全合并：
```json
{
  "mcpServers": {
    "exmind": {
      "type": "http",
      "url": "$mcpEndpointUrl"
    }
  }
}
```''';

      case HarnessClientKind.codex:
        return '''
- 定位 Codex CLI 配置文件 `~/.codex/config.toml`（若目录或文件不存在则自动创建）。
- 保留文件内其他已有配置，检查是否已有 `[mcp_servers.exmind]`，按如下 TOML 片段新增或更新：
```toml
[mcp_servers.exmind]
url = "$mcpEndpointUrl"
```''';

      case HarnessClientKind.cursor:
        return '''
- 优先定位当前项目的 `.cursor/mcp.json` 或用户全局 `~/.cursor/mcp.json`（若使用 Windsurf，则为 `~/.codeium/windsurf/mcp_config.json`）。
- 保留原有 `mcpServers` 条目，安全合并以下配置：
```json
{
  "mcpServers": {
    "exmind": {
      "type": "streamable-http",
      "url": "$mcpEndpointUrl"
    }
  }
}
```''';

      case HarnessClientKind.universal:
        return '''
- 自动识别你当前所处的本地 Agent / IDE 宿主环境，并更新对应的 MCP 配置（保留全部已有条目，切勿覆盖清空）：
  - **Claude Code**：执行 `claude mcp add --transport http exmind $mcpEndpointUrl`，或合并到 `~/.claude.json`；
  - **Codex CLI**：在 `~/.codex/config.toml` 中写入 `[mcp_servers.exmind]` 与 `url = "$mcpEndpointUrl"`；
  - **Cursor / Windsurf**：合并到 `.cursor/mcp.json`、`~/.cursor/mcp.json` 或 `~/.codeium/windsurf/mcp_config.json`；
  - **Antigravity 或通用 JSON MCP 客户端**：合并到对应 `mcp_config.json` 的 `mcpServers.exmind`（`"type": "streamable-http"`, `"url": "$mcpEndpointUrl"`）。
- 如果当前工具暂不支持 Streamable HTTP MCP，可改用本机轻量 REST Hook（`POST $hookBaseUrl/bind`、`POST $hookBaseUrl/todos`、`POST $hookBaseUrl/report`）完成进度回传。''';
    }
  }
}
