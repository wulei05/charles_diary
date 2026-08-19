# Mac 菜单栏活动回顾助手 — 设计文档

- 日期：2026-08-19
- 状态：已确认，待编写实现计划
- 平台：macOS 13+（Apple Silicon / Intel）

## 1. 目标

一个常驻 macOS 菜单栏的原生 App，后台采集有语义的活动流（活跃 App、窗口标题、Chrome 当前 tab），存储在本地数据库中。每晚用可配置的 AI 引擎（默认 DeepSeek）总结"今天做了啥"，每早结合用户的待办生成"今天该做啥"，并通过系统通知推送。

非目标（明确排除）：
- 不做全量键盘输入记录 / 键盘监听。
- 不做截图、剪贴板、输入内容采集。
- 不采集除当前 tab 外的全部 Chrome tab 快照（本期只记当前活跃 tab）。
- 无云端后端；除用户自行配置的 AI API 外不联网。

## 2. 技术栈

- Swift + SwiftUI，`MenuBarExtra` 实现菜单栏 App。
- 本地存储：SQLite，使用 GRDB.swift。
- 数据仅存本机，无服务器、无云同步。
- AI 调用：`URLSession` 请求 OpenAI 兼容的 chat completions 接口。

## 3. 系统模块

系统拆成以下相互独立、通过明确接口通信的单元：

### 3.1 Sampler（采集器）
- 职责：定时采集当前活动快照，合并成活动区间，写入数据库。
- 采样间隔：默认 5 秒，可在设置中调整。
- 每次采样记录字段：时间戳、活跃 App bundle id、App 显示名、窗口标题、（Chrome 时）当前 tab 标题、当前 tab URL。
- 采集来源：
  - 活跃 App：`NSWorkspace.shared.frontmostApplication`。
  - 窗口标题：Accessibility API（`AXUIElement`），需辅助功能权限。
  - Chrome 当前 tab：AppleScript（`tell application "Google Chrome" ... active tab`），需自动化权限。
- 区间合并：连续采样中"App + 窗口标题 + tab URL"相同的样本合并为一个活动区间（start、end、时长）。切换时收尾上一段、开启新一段。
- 空闲检测：通过系统空闲时间（如 `CGEventSource.secondsSinceLastEventType`）判断，超过阈值（默认 3 分钟）标记为 idle，不计入活动区间。
- 排除规则：可配置的 App 排除列表（如密码管理器），命中的活动只记为 "Private"，不记录窗口标题与 URL。
- 依赖：数据库、设置、权限管理器。

### 3.2 Store（存储层）
- 职责：封装 SQLite 读写，提供活动区间、待办、报告、设置的持久化。
- 表结构（初版）：
  - `activity_intervals(id, start_ts, end_ts, bundle_id, app_name, window_title, tab_title, tab_url, is_idle)`
  - `todos(id, title, created_ts, done, done_ts)`
  - `reports(id, kind, date, content_markdown, created_ts)`（kind = morning | evening）
  - 设置存 `UserDefaults`（非敏感）+ Keychain（API Key）。
- 依赖：GRDB。

### 3.3 Aggregator（聚合器）
- 职责：把某一天的原始活动区间聚合成紧凑摘要，供 AI 使用。
- 输出：按 App / 域名分组的用时统计 + 关键窗口标题/URL 列表，控制在合理 token 量内。
- 依赖：Store。

### 3.4 AIClient（AI 客户端）
- 职责：调用可配置的 OpenAI 兼容接口，生成报告文本。
- 配置项：base URL、API Key（存 Keychain）、模型名。默认预填 DeepSeek 配置。
- 两个方法：
  - `generateEveningReport(summary)` → "今天做了啥" Markdown。
  - `generateMorningReport(recentSummaries, todos)` → "今天该做啥 + 优先级" Markdown。
- 只发送聚合摘要，不发原始逐条数据。
- 错误处理：网络/鉴权失败时返回可读错误，报告标记为生成失败，可手动重试。
- 依赖：Aggregator 输出、设置。

### 3.5 Scheduler（调度器）
- 职责：在设定时间触发早/晚报生成，并推送通知。
- 默认时间：晚报 21:00，早报 08:00，均可配置。
- 生成后写入 `reports` 表，并通过 `UserNotifications` 弹通知。
- 依赖：AIClient、Store、通知。

### 3.6 UI（菜单栏面板）
- `MenuBarExtra` 图标，点开显示以下标签页：
  - 今天：活动时间线（区间列表）+ 各 App 用时统计。
  - 报告：今天与历史的早/晚报（Markdown 渲染）。
  - 待办：目标/待办列表，可增删、勾选完成。
  - 设置：AI 配置、采样间隔、报告时间、排除 App 列表、权限状态、暂停采集开关。
- 依赖：Store、AIClient（手动重生成报告）、权限管理器。

### 3.7 PermissionsManager（权限管理）
- 职责：检测并引导授予辅助功能、自动化(Chrome)、通知权限。
- 首次启动引导流程；设置页展示各权限当前状态与前往系统设置的入口。

## 4. 数据流

1. Sampler 每 5 秒采样 → 合并区间 → 写 `activity_intervals`。
2. 到晚报时间：Scheduler → Aggregator 聚合当天 → AIClient 生成晚报 → 存 `reports` → 通知。
3. 到早报时间：Scheduler → Aggregator 聚合近 2–3 天 + 读 `todos` → AIClient 生成早报 → 存 `reports` → 通知。
4. 用户点通知或菜单栏图标 → UI 从 Store 读取展示。

## 5. 错误处理

- 采集失败（权限缺失/AppleScript 报错）：跳过该字段，记录降级样本，不崩溃；UI 权限状态提示。
- AI 失败：报告标记失败并可重试；不阻塞采集。
- 数据库错误：记录日志，采集尽量不丢；启动时做 schema 迁移。

## 6. 隐私

- 全部数据仅存本地。
- "暂停采集"开关。
- 可配置 App 排除列表，命中项不记录标题与 URL。
- API Key 存 Keychain。

## 7. 默认值汇总

- 采样间隔：5 秒
- 空闲阈值：3 分钟
- 晚报时间：21:00
- 早报时间：08:00
- 默认 AI：DeepSeek（OpenAI 兼容）

## 8. 本期范围与后续

本期实现：采集、存储、聚合、AI 早/晚报、通知、菜单栏 UI、待办、权限引导、隐私开关。

后续可选（不在本期）：全量 Chrome tab 快照、截图、跨设备同步、报告导出到文件/邮箱/IM、更多统计图表。
