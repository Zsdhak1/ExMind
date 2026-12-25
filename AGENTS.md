# ExMind 开发协作与进度自举守则

本项目（ExMind）使用自身桌面端内置的本地 MCP 服务（默认 `http://127.0.0.1:47831/mcp`）管理研发路线图与任务进度。

## 主动同步开发进度（必做）
当 ExMind 桌面端正在运行且本地 MCP 可连通时，请在以下 3 个关键节点主动调用 MCP 同步进度，让用户直接在导图画布上看到实时状态：

1. **开始任务前**：调用 `list_projects` 定位目标节点（若尚无对应阶段或子任务节点，调用 `add_child_nodes` 补齐），并立即调用 `bind_harness_session` 绑定当前会话（提供人类可读的 `sessionTitle`、`workspacePath` 与初始 `todos`）。
2. **推进里程碑时**：每完成一个关键子步骤或调整实施方向，主动调用 `update_harness_todos` 刷新勾选状态与一句精炼进展摘要（不写入大段日志）。
3. **验证通过并提交后**：必须调用 `report_harness_result`（`status: "done"`、`markNodeDone: true`、`appendToNote: true`）回写最终结论与测试结果，同步勾选任务节点。

> 若 ExMind 桌面端当前未启动导致本地端口不可达，可正常推进开发，待桌面端拉起后再补齐状态同步。

## 项目工程与发布硬约束

1. **发布版本必写中文更新说明**：每次推送版本标签触发 GitHub Release 后，必须在流水线完成时用中文编写面向用户的结构化 Release 说明（含核心改动、分平台安装/升级说明、测试版通道提示），不得只保留 GitHub 自动生成的英文提交列表。
2. **Windows 原生后台操作禁止依赖 PowerShell 脱离启动**：自更新、进程接管等脱离式 Windows 操作严禁通过 `ProcessStartMode.detached` 拉起 `powershell.exe` 或使用 `-ExecutionPolicy Bypass -WindowStyle Hidden`（既会导致 PowerShell 5.1 `ConsoleHost` 无控制台异常中止，也会触发火绒等安全软件脚本拦截）；必须使用静态链接 CRT（`/MT`）的纯 Win32 GUI 原生程序（如 `windows/updater/exmind_updater.exe`）。
3. **Android Deep Link 与 OAuth 守则**：移动端与无 `gh` CLI 桌面端复用线上 `https://exmind.hljup.cn/auth/github/native/*` 一次性会话 OAuth（令牌绝不放进 URL 或落盘）；Android `MainActivity` 拦截 `exmind://auth` 回调后必须清除 `intent.data`，避免触发 Flutter 默认深链路由向 `MaterialApp` 推入未知页面。
4. **产品边界与组件规范**：
   - UI 优先使用本地组件库 `AetherUI-Flutter`（简称 AUI），**严禁直接修改外部 AUI 仓库代码**，发现缺口时输出可操作建议。
   - 全部界面文案、命令名与内部标识保持原创去溯源化，不残留竞品名称或直译线索。
   - 严格遵循仓库 `MITNC-1.0` 协议，代码、预设与文档中不引入 Claude / Anthropic 支持或字样。
