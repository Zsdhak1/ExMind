# ExMind 开发协作与进度自举守则

本项目（ExMind）使用自身桌面端内置的本地 MCP 服务（默认 `http://127.0.0.1:47831/mcp`）管理研发路线图与任务进度。

## 主动同步开发进度（必做）
当 ExMind 桌面端正在运行且本地 MCP 可连通时，请在以下 3 个关键节点主动调用 MCP 同步进度，让用户直接在导图画布上看到实时状态：

1. **开始任务前**：调用 `list_projects` 定位目标节点（若尚无对应阶段或子任务节点，调用 `add_child_nodes` 补齐），并立即调用 `bind_harness_session` 绑定当前会话（提供人类可读的 `sessionTitle`、`workspacePath` 与初始 `todos`）。
2. **推进里程碑时**：每完成一个关键子步骤或调整实施方向，主动调用 `update_harness_todos` 刷新勾选状态与一句精炼进展摘要（不写入大段日志）。
3. **验证通过并提交后**：必须调用 `report_harness_result`（`status: "done"`、`markNodeDone: true`、`appendToNote: true`）回写最终结论与测试结果，同步勾选任务节点。

> 若 ExMind 桌面端当前未启动导致本地端口不可达，可正常推进开发，待桌面端拉起后再补齐状态同步。
