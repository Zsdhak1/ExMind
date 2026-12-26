<div align="center">

<img src="web/favicon.svg" alt="ExMind Logo" width="84" height="84" />

# ExMind

**本地优先、面向个人与 AI 协作的跨平台思维导图与项目管理工作台**

支持 Windows 桌面端、Android 移动端与在线 Web 版

[![Web App](https://img.shields.io/badge/在线体验-exmind.hljup.cn-3B6EF5?style=flat-square)](https://exmind.hljup.cn)
[![Releases](https://img.shields.io/github/v/release/Zsdhak1/ExMind?include_prereleases&style=flat-square&label=最新版本)](https://github.com/Zsdhak1/ExMind/releases)
[![Platforms](https://img.shields.io/badge/平台-Windows%20%7C%20Android%20%7C%20Web-10B981?style=flat-square)](#快速体验与下载)
[![License](https://img.shields.io/badge/License-MITNC--1.0-orange?style=flat-square)](./LICENSE)

[在线体验](https://exmind.hljup.cn) · [下载安装](#快速体验与下载) · [核心功能](#核心功能) · [常用操作](#常用操作速查) · [本地运行](#本地运行与自托管)

</div>

---

## 界面预览

<table>
  <tr>
    <td align="center" width="66%">
      <img src="docs/images/desktop-canvas.png" alt="ExMind 桌面端导图画布" />
      <br />
      <sub>桌面端无限画布与节点快捷编辑</sub>
    </td>
    <td align="center" width="34%">
      <img src="docs/images/mobile-canvas.png" alt="ExMind 移动端画布视图" />
      <br />
      <sub>移动端画布适配（390px）</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="66%">
      <img src="docs/images/desktop-home.png" alt="ExMind 桌面端项目主页" />
      <br />
      <sub>项目统一管理主页与实时微缩预览</sub>
    </td>
    <td align="center" width="34%">
      <img src="docs/images/mobile-home.png" alt="ExMind 移动端项目主页" />
      <br />
      <sub>移动端项目主页</sub>
    </td>
  </tr>
</table>

---

## 核心功能

### 自由流畅的思维导图画布
- **多结构与整图配色**：支持思维导图、向左/向右逻辑图、括号图、组织结构图与多套整图配色方案，随时一键切换深浅主题。
- **精细化布局与视觉整理**：支持自由拖拽节点并一键归位、跨分支联系线（可自由拖拽调整连接方向与位置）、外框、分支概要，以及随缩放自适应密度的点阵参考网格。
- **聚焦与多画布切换**：支持单项目内创建多张子画布、画布小地图、沉浸模式、分支专注高亮与钻取只看当前分支。

### 不止于文字的多形态节点
- **丰富的节点类型**：除支持 Markdown 排版与画布行内换行的标准主题外，还支持微型清单、代码卡片、网页书签、关键指标、标注卡、独立图片节点、文件节点（支持直接预览 PDF 等文档内容并随时折叠收纳）以及自由节点。
- **高效编辑工具**：内置节点模板与自定义模板，支持现有节点一键无损转换类型；选中节点或连线即弹出浮动快捷编辑栏，直接调整样式、颜色、形状与线型。
- **项目级待办与查找替换**：左侧可展开悬浮待办侧栏，集中查看并勾选整张导图中的全部任务与清单；支持全图查找、筛选与批量替换。

### 项目管理与成果沉淀
- **统一项目主页**：以实时导图预览卡集中管理所有项目，支持星标置顶、快速搜索、排序与回收站恢复。
- **核心交付物汇总与 STAR 总结**：给重要成果节点标星后，可在跨项目交付物中心统一筛选整理，结合内置 AI 一键生成用于周报、述职或简历的结构化 STAR 总结，也支持直接导出 Markdown。

### 内置 AI 助手与本地 Agent 协同
- **内置 AI 助手**：支持接入主流 AI 服务商及本地模型（如 Ollama），在画布中直接完成一句话生成导图、拆解子节点、围绕单个节点展开独立对话，并将对话回复一键转为子分支。
- **本地 MCP 实时联动**：桌面端内置本地 MCP 服务，在应用内选好你的本地 AI 工具（如 Antigravity、Codex CLI、Cursor / Windsurf 等），一键复制接入提示词发给 Agent，即可让它自动在导图上同步任务清单、推进状态并回写最终结论。

### 多端同步与全平台体验
- **本地优先与开放格式**：所有导图以明文 JSON 保存在本地，支持导入 `.xmind`、Markdown 与 JSON，导出高清 PNG 图片（支持直接复制）、Markdown 与 JSON。
- **GitHub 私有库同步**：登录后自动创建并关联你的个人 GitHub 私有仓库，实现多设备自动同步，数据完全归自己掌控。
- **桌面与移动全适配**：覆盖 Windows 桌面端、Android 手机端与移动 Web 浏览器，支持触控单指平移、双指缩放、长按菜单与手机窄屏专属交互布局；内置可反复练习的「上手示例」教学导图，帮助快速上手。

---

## 快速体验与下载

### 在线 Web 版（免安装）
直接访问 **[https://exmind.hljup.cn](https://exmind.hljup.cn)**，电脑与手机浏览器打开即用，新版本发布后会在应用内提示更新。

### 安装包下载
前往 **[GitHub Releases](https://github.com/Zsdhak1/ExMind/releases)** 下载对应平台版本：
- **Windows**：提供标准安装程序（`*-windows-x64-setup.exe`）与免安装便携压缩包（`*-windows-x64.zip`）
- **Android**：提供分架构与通用 APK 安装包

早期 Android 测试包（包括原版 beta.4 和 beta.5）使用临时证书。遇到签名冲突时，先逐个项目「导出完整 JSON 备份」到下载目录，另存附件原件，确认备份可读后再卸载旧版。安装使用固定发布证书的版本并导入备份。此后建议沿用同一架构的安装包升级，避免从分架构包切换到版本号较低的通用包。

开发者可用 `flutter run` 调试。发布构建优先读取 `android/key.properties`，其次读取 `~/.android/exmind/key.properties`。请使用原发布密钥，配置 `storeFile`（绝对路径或相对 `android/`）、`storePassword`、`keyAlias` 和 `keyPassword`。用 `gradlew :app:verifyReleaseCertificate` 在 Android 工程中核对证书。请将密钥和密码加密备份，切勿提交到仓库。更换 `android/release-cert.sha256` 无法让旧安装接受新证书。

### 版本更新通道
客户端支持应用内自动检查更新，默认仅接收正式版；如需抢先体验新功能，可在「偏好设置」中手动开启测试版（Beta）更新通道，并可随时切回正式版。

---

## 常用操作速查

| 场景 | 快捷方式 / 手势 | 说明 |
| --- | --- | --- |
| 节点编辑 | `Tab` / `Enter` | 新建子节点 / 新建同级节点 |
| 行内换行 | `Ctrl + Enter` | 在画布直接编辑节点时插入换行 |
| 快速编辑 | 双击节点 / `F2` | 进入节点行内编辑 |
| 任务勾选 | `Space` | 勾选或取消完成当前任务节点 |
| 自由节点 | 双击空白画布 | 在任意位置新建独立自由节点 |
| 跨分支标注 | `Ctrl + Shift + R / B / S` | 添加跨分支联系线 / 外框 / 分支概要 |
| 命令与查找 | `Ctrl + K` / `Ctrl + F` | 打开全局命令面板 / 画布查找替换 |
| 视图切换 | `Ctrl + H` / `Ctrl + \` / `Ctrl + Shift + T` | 项目主页 / 左侧导航栏 / 项目待办浮栏 |
| 缩放与居中 | `Ctrl + 0` / `Ctrl + 1` | 适应屏幕 / 恢复 100% 视图 |
| 触控手势 | 单指拖动 / 双指捏合 / 长按 | 平移画布 / 缩放画布 / 弹出上下文菜单 |

> 在应用内按 `Ctrl + Shift + /` 或从帮助菜单打开「快捷键一览」可随时查看完整操作表。

---

## 本地运行与自托管

### 环境要求
- Flutter / Dart SDK（`Dart ^3.14.3`）

### 用 MCP 整理已有节点

内置 MCP 服务 1.3.0 起支持 `update_nodes`。先用 `get_node_context` 确认画布、节点和项目版本，再将返回的 `projectRevision` 填入 `expectedRevision`。以下示例将任务移到指定分组的第一位，同时改名并展开分组。

```json
{
  "projectId": "proj_example",
  "sheetId": "sheet_1",
  "expectedRevision": 12,
  "updates": [
    {"nodeId": "task_a", "title": "验证移动端布局", "parentId": "group_b", "index": 0},
    {"nodeId": "group_b", "isCollapsed": false}
  ]
}
```

同一画布的操作按数组顺序执行。`index` 从 0 开始，按移出原位置后的列表计算。只传 `index` 可在同级排序，换父节点时省略它则追加到末尾。移动会保留子树、备注、附件和会话。改动当前画布根标题也会更新项目名称。

任一操作校验失败，整批不写入，`updateIndex` 指出失败项。收到 `VERSION_CONFLICT` 时请重新读取项目并核对差异。当前项目可一次撤销整批修改，后台项目直接保存，操作时无需切换项目。

### 常用开发命令
```bash
# 获取依赖
flutter pub get

# 运行桌面端或网页端
flutter run -d windows
flutter run -d chrome

# 运行静态检查与测试
flutter analyze
flutter test
```

### 自托管网页版与 GitHub 登录服务
如需在自己的服务器上部署网页版及 GitHub OAuth 登录回调服务，请参考 [server/github-oauth/README.md](./server/github-oauth/README.md)。

---

## 字体与协议

- **字体声明**：本项目内置精简版 MiSans 字体，相关许可声明见 [assets/fonts/NOTICE.txt](./assets/fonts/NOTICE.txt)。
- **许可协议**：本项目采用 **MIT + NO CLAUDE License (MITNC-1.0)**（`LicenseRef-MITNC-1.0`，源码可用协议），详见根目录 [LICENSE](./LICENSE) 文件。除协议明确排除的主体外，其他个人与组织均可按条款自由使用、修改与分发。
