---
name: exmind-release
description: >-
  Runbook for releasing ExMind beta/stable versions on GitHub (Windows, Android, Web),
  deploying server-side OAuth/share updates to exmind.hljup.cn, and writing required
  Chinese release notes. Use when the user asks to publish a release, cut a beta tag,
  package Android APK or Windows installer via GitHub Actions, or deploy backend updates.
---

# ExMind 发版与服务端同步手册

## 1. 发版前检查
1. 运行 `flutter analyze` 与相关单元测试（涉及服务端时同步运行 `python -m unittest discover -s server\github-oauth -p "test_*.py" -v`）。
2. 检查 `git status --short`，**只暂存与本次任务相关的文件**，勿混入无关本地修改（如未跟踪的 `plugins/` 目录或外部修改的 `.gitignore`）。
3. 若改动涉及 `server/github-oauth/oauth_server.py`，优先同步部署到线上服务器再发布依赖它的客户端版本：
   - 远端主机：`gcp@35.212.152.180`（SSH 密钥 `~/.ssh/id_ed25519`）
   - 部署路径：`/opt/exmind-oauth/oauth_server.py`（属主 `exmind:exmind`，权限 `0755`）
   - 重启并核验：`sudo systemctl restart exmind-oauth && sudo systemctl is-active exmind-oauth`，并请求 `https://exmind.hljup.cn/auth/github/health` 验证状态。

## 2. 提交、打标与流水线跟踪
1. 提交并推送到 `origin main`。
2. 创建附注标签并推送（测试版遵循 `vX.Y.Z-beta.N`，正式版遵循 `vX.Y.Z`）：
   - `git tag -a <tag> -m "ExMind <tag> (...)"`
   - `git push origin <tag>`
3. 使用 `gh run list` 获取并一次性跟踪三条自动触发的流水线直到全部 `success`：
   - `CI`（`main`）
   - `Windows Installer`（`<tag>`，含静默安装与 `exmind_updater.exe` 冒烟核验）
   - `Release Multi-Platform`（`<tag>`，含 Windows ZIP/Setup、Android 分架构/通用 APK + AAB、Web、`SHA256SUMS.txt`、`latest.json`）

## 3. 补齐中文更新说明并核验产物（必做）
1. 流水线全部通过后，**必须**调用 `gh release edit <tag> --notes ...` 覆盖默认英文自动日志，写入面向用户的中文更新说明，结构包含：
   - **本次核心更新**：按用户可感知的价值分点概括（不堆砌内部变量名或无意义提交 hash）。
   - **下载与安装说明**：
     - Android：提示现代手机优先选 `arm64-v8a.apk`，不确定选 `universal.apk`；
     - Windows：提示安装包与便携自动更新路径。
   - **测试版提示**（仅预发布版）：提醒需在「设置 → 关于与版本更新」开启测试版通道。
2. 调用 `gh release view <tag> --json tagName,isPrerelease,url,assets` 核对预发布标记与资产数量（完整发布通常为 11 项资产），向用户回报 Release 链接与关键下载项。
