# AI Usage Monitoring — 跨设备快速部署指南（可直接发送给无上下文 Agent）

> **使用方式**：在公司 Mac 上插上移动硬盘后，将本文件（或全文内容）直接发给任意 AI Agent（如 Antigravity / Codex / Claude Code），并附上一句：**「请严格按这份文档帮我把桌面用量监控组件部署到这台 Mac 上。」**

---

## 一、项目概况

- **项目名称**：`AI Usage Monitoring`（安装包名 `/Applications/Antigravity Usage.app`，Bundle ID：`com.antigravity.usagewidget`）
- **源码位置**：位于当前移动硬盘根目录下的 `Token statistics ` 目录（⚠️ **注意目录名末尾有一个空格**，典型路径为 `/Volumes/Shield/Token statistics `，如盘符不同请先 `ls /Volumes` 确认实际挂载路径，所有 shell 命令中的路径必须加双引号）。
- **技术栈**：纯原生 macOS Swift + SwiftUI + AppKit，**无需安装完整 Xcode**，只需系统有 Xcode Command Line Tools（`swiftc`）即可通过 `scripts/build.sh` 一键编译、生成 `.icns` 图标、签名并安装到 `/Applications/Antigravity Usage.app`。
- **独立运行特性**：编译安装到 `/Applications/Antigravity Usage.app` 后，运行时**零依赖移动硬盘**，拔掉移动硬盘后本机照常运行与开机自启。
- **监控数据源**：
  1. **Antigravity 配额**：调用官方 CLI `~/.local/bin/agy usage --json`（实时 5 小时滚动配额 + 每周配额 + 重置倒计时）。
  2. **OpenAI Codex 配额与套餐周期**：调用官方 `~/.local/bin/codex app-server` 的 `account/rateLimits/read` JSON-RPC 协议（实时 5h / 周 / 30 天配额与套餐），并复用 `~/.codex/auth.json` 登录态静默同步 `backend-api/subscriptions` 套餐月度周期（含 JWT 月度锚点离线推算兜底，缓存于 `codex_subscription_v1.json`）。
  3. **每日 Token 热力日历与多设备离线双向同步**：增量扫描本机 `~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl` 与 `~/.codex/sessions/**/*.jsonl`，按全局唯一会话 ID（`agy:<uuid>` / `codex:<rollout>`）持久化归档至 `~/Library/Application Support/com.antigravity.usagewidget/multi_device_ledgers_v1.json`；当检测到移动硬盘接入时，自动通过 `sync/devices/<deviceId>.json` 双向合并所有历史天数的多机账本（支持隔多天/多周集中同步，拔掉硬盘后本机仍完整保留多设备合并数据）。
  4. **Codex 实时执行模型与防降智监控**：3 秒级增量文件字节偏移追踪 `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` 与 `~/.codex/config.toml`，核对服务端实际回包模型（`token_usage_record.model`）、重路由降级事件（`model_reroute` / `safety_buffering`）、思考档位（`reasoning_effort`）、子代理降档、本轮思考 Token 占比及上下文自动压缩次数（`compacted`）。
  5. **Codex 官方免费重置卡与全局额外清零雷达**：静默监控官方 `wham/rate-limit-reset-credits` 免费手动重置卡到账状态（缓存于 `codex_reset_credits_v1.json`），并对接公开重置雷达 `whenreset.uk/api/radar.json` 预测 Tibo 不定期全员清零窗口（缓存于 `codex_reset_radar_v1.json`，全程仅卡片内静默展示，不弹系统通知）。

---

## 二、给 Agent 的标准执行步骤（请按顺序自动执行）

### Step 1：确认环境与项目路径
1. 检查是否为 macOS，并确认 `swiftc` 可用：
   ```bash
   sw_vers && which swiftc
   ```
   - 如果缺少 `swiftc`，提示用户运行 `xcode-select --install` 安装命令行工具。
2. 定位移动硬盘上的源码目录（注意末尾空格）：
   ```bash
   PROJECT_DIR="/Volumes/Shield/Token statistics "
   ls -la "$PROJECT_DIR/scripts/build.sh"
   ```
   - 如果不在 `/Volumes/Shield`，通过 `find /Volumes -maxdepth 2 -name "Token statistics*"` 查找实际路径并赋值给 `PROJECT_DIR`。

### Step 2：检查并安装官方 CLI 数据源
1. **检查 Antigravity CLI (`agy`)**：
   ```bash
   PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" command -v agy || echo "MISSING_AGY"
   ```
   - 如未安装，先征得用户同意或直接执行官方安装脚本：
     ```bash
     curl -fsSL https://antigravity.google/cli/install.sh | bash
     ```
   - 验证登录态与实时数据：
     ```bash
     "$HOME/.local/bin/agy" --version && "$HOME/.local/bin/agy" usage --json
     ```
   - 若提示未登录，请告知用户在终端运行 `~/.local/bin/agy` 完成一次 Google 浏览器登录（若公司电脑已登录 `Antigravity.app`，通常会自动复用登录态无需重复登录）。

2. **检查 OpenAI Codex CLI (`codex`)**：
   ```bash
   PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" command -v codex || which codex || echo "MISSING_CODEX"
   ```
   - 如果 `codex` 安装在非标准 npm 全局目录（例如 `~/.npm-global/bin/codex`），请执行 `mkdir -p "$HOME/.local/bin" && ln -sf "$(realpath "$(which codex)")" "$HOME/.local/bin/codex"` 建立软链，确保 macOS GUI 应用在脱离终端 `PATH` 时也能正常定位 `codex`。
   - 如果公司电脑已安装并登录 `codex`，插件会自动拉取 Codex 配额。
   - 如果公司电脑**没有**安装 `codex`（或用户不需要在公司电脑监控 Codex），**不需要报错阻塞**——插件可正常运行，只需告知用户可在小组件 `⋯` 菜单 →「显示平台」切换为「仅 Antigravity」，或稍后安装登录 `codex` 即可自动生效。

### Step 3：一键编译并安装到本机 `/Applications`
执行项目自带构建脚本（会自动在本地 APFS 临时目录组装与 `codesign`，规避移动硬盘 ExFAT `._*` 签名报错，并复制到 `/Applications/Antigravity Usage.app`）：

```bash
chmod +x "$PROJECT_DIR/scripts/build.sh"
bash "$PROJECT_DIR/scripts/build.sh" --install
```

**注意事项（如遇异常排查）**：
- 若 Swift 6 环境下报 `@State` / `SwiftUIMacros` 相关错误：本项目已特意避免使用 `@State` 宏（改用 `@StateObject`），正常应零报错零警告编译通过。
- 确保不要修改固定标题 **`AI Usage Monitoring`**（见 `Sources/WidgetView.swift`）。

### Step 4：启动应用并配置默认推荐偏好
1. 确保桌面层级为「贴合桌面」（不遮挡其他软件窗口）：
   ```bash
   defaults write com.antigravity.usagewidget windowLevelMode desktop
   ```
2. 启动应用：
   ```bash
   open "/Applications/Antigravity Usage.app"
   ```
3. 验证进程、签名、窗口层级及缓存是否正常：
   ```bash
   sleep 3
   pgrep -fl AntigravityUsage
   codesign -v "/Applications/Antigravity Usage.app" && echo "SIGNATURE_OK"
   swift -e '
   import CoreGraphics
   import Foundation
   if let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
       for w in list where (w[kCGWindowOwnerName as String] as? String) == "Antigravity Usage" {
           print("Layer:", w[kCGWindowLayer as String] ?? "?", "Bounds:", w[kCGWindowBounds as String] ?? "?")
       }
   }
   '
   ```
   - 预期：`AntigravityUsage` 进程存活、`SIGNATURE_OK`、窗口层级为负数（桌面壁纸层，如 `-2147483602`），宽度 `344`。

### Step 5：（可选）开启开机自启动
如果用户希望公司电脑每次开机自动显示该桌面小组件：
- 方式 A：点击小组件右上角 `⋯` →「更多设置...」→ 打开 **「登录时自动启动」** 开关。
- 方式 B：或由 Agent 直接写入 `~/Library/LaunchAgents/com.antigravity.usagewidget.plist`，`ProgramArguments` 指向 `/Applications/Antigravity Usage.app/Contents/MacOS/AntigravityUsage` 并设置 `RunAtLoad = true`。

---

## 三、部署完成后的快速使用说明（可转告用户）

- **拖动与锁定位置**：解锁状态下按住卡片任意非右上角区域拖动即可调整位置，松手自动记忆；调整好后点右上角 `⋯` → **「锁定当前位置」** 防止误拖。
- **Token 用量日历**：点击卡片底部 **「今日 Token · 用量日历 ›」** 可弹出月度热力日历，统计本机 Antigravity + Codex 每日 Token 消耗明细（悬停可看精确到个位的千分位数值）。
- **刘海屏兼容**：在 MacBook Air/Pro 上点击 `⋯` → **「更多设置...」** 或打开日历时，面板会自动紧贴小组件侧边弹出，避开顶部摄像头刘海。
- **拔掉移动硬盘**：部署完成后可随时安全弹出移动硬盘，本机 `/Applications/Antigravity Usage.app` 完全独立运行，不受影响。
- **公司 / 家里双机离线同步说明**：另一台 Mac 只需插上移动硬盘执行一次 `bash "$PROJECT_DIR/scripts/build.sh" --install && open "/Applications/Antigravity Usage.app"` 升级插件即可。此后无需每天携带硬盘——无论隔几天还是几周，只要将移动硬盘插上任意一台 Mac，插件监听到磁盘挂载后会在 1~2 秒内自动双向合并所有历史日期的 Token 账本（拔掉硬盘后双机合并总计依然保留在本机）。
- **后续如需把源码留一份在公司本机**：可将 `"$PROJECT_DIR"` 完整复制到公司电脑本地目录（如 `~/Projects/AIUsageMonitoring`）。

---

## 四、版本迭代与工作日志（Work Log）

### 2026-12-14 — 跨设备本机部署 & 顶部菜单栏图标显隐配置

1. **本机环境初始化与 CLI 软链兼容**
   - 安装官方 Antigravity CLI（`~/.local/bin/agy`）并验证实时配额数据。
   - 修复 macOS GUI 进程不继承终端 `.zshrc` 自定义 npm 全局路径（`~/.npm-global/bin`）的问题，将本机 `codex` 软链至 `~/.local/bin/codex`，确保开机自启与桌面独立运行时均可稳定拉取双平台配额。
2. **新增「显示顶部菜单栏图标」配置（`showMenuBarIcon`）**
   - **需求背景**：支持在仅保留桌面壁纸层小组件时，彻底隐藏 macOS 顶部菜单栏图标（`✨ G.. C.. X..`）。
   - **实现细节**：
     - `Sources/Models.swift`：`WidgetSettings` 新增 `showMenuBarIcon` 持久化开关（默认 `true`），并加入**防全隐死锁保护**——当用户同时关闭「桌面小组件」与「顶部菜单栏图标」时自动保留其一，避免无 Dock 图标应用彻底隐身。
     - `Sources/MenuBarController.swift`：将 `NSStatusItem` 改为按需动态创建与 `NSStatusBar.system.removeStatusItem` 彻底卸载，隐藏时零菜单栏占位残影；菜单栏右键菜单新增「隐藏顶部菜单栏图标」快捷项。
     - `Sources/WidgetView.swift`：在设置面板（关闭时自动置灰「菜单栏样式」下拉框）、桌面小组件右上角 `⋯` 菜单与桌面右键菜单三处同步提供显隐开关。
     - `Sources/AppDelegate.swift`：实现 `applicationShouldHandleReopen`，再次双击启动 App 时自动唤起小组件与设置面板。

---

### 2026-12-15 — 新增 Codex 实时执行模型核验与防降智监控引擎

1. **需求背景**
   - 实时监测 Codex 执行任务时服务端真实使用的模型与思考档位，第一时间识别静默换模、降档、偷懒少思考及长会话上下文压缩失忆等“体感降智”问题。
2. **核心实现（`Sources/CodexLiveMonitorService.swift`）**
   - **高性能增量流式追踪**：以 3 秒周期按文件字节偏移（`FileHandle.seek(toOffset:)` + 256KB 分块字节特征预筛）增量追踪 `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`，单次空闲检查 `< 0.1ms`，即使面对 160MB+ 超大会话日志也保持近零 CPU 与内存开销。
   - **多维降智与换模检测规则**：
     1. **服务端回包模型核验**：对比 `turn_context.model`（请求模型）、`~/.codex/config.toml`（全局默认模型）与 `token_usage_record.payload.model`（OpenAI `response.completed` 实际回包模型），不一致立即标红告警。
     2. **官方重路由与安全加速降级捕获**：解析 Codex 协议内置的 `event_msg:model_reroute`（`from_model → to_model`）与 `safety_buffering`（`faster_model`）事件并标红提示。
     3. **思考档位（`reasoning_effort`）与子代理（Subagent）降档检测**：监控当前会话及近 15 分钟活跃子代理是否存在低于全局配置的模型或思考档位（如 `xHigh/High` 被降为 `Med/Low`）。
     4. **高档位低思考占比预警**：统计当前轮次 `reasoning_output_tokens / output_tokens`，在高思考档位且长输出（`≥ 1500 tokens`）下思考占比 `< 3%`（或 `0` 思考）时标橙提示。
     5. **长会话自动压缩计数（`compacted`）**：追踪会话触发 `MidTurn ContextLimit` 自动摘要压缩次数，达到 `≥ 3` 次时标橙提醒（防止上下文细节丢失引发“失忆型降智”）。
3. **界面集成**
   - 在 Codex 桌面卡片底部、精简条模式、菜单栏弹窗及悬停 Tooltip 中展示实时运行状态灯（蓝色 `执行中` / 绿色空闲 / 橙红异常）、模型名、思考档位胶囊与思考占比。
   - 更新 `scripts/build.sh`、`AppDelegate.swift`、`DesktopWidgetWindow.swift`（监听快照变化自动调整窗口高度）。

---

### 2026-12-17 ~ 2026-12-18 — 官方重置卡监控、Tibo 全局重置雷达与极简卡片视觉重构

1. **卡片命名精简（2026-12-17）**
   - `Sources/Models.swift`：将 Antigravity 第三方模型组卡片标题由 `Claude · GPT` 精简为 **`Claude`**。
2. **接入 Codex 套餐月度周期、官方免费重置卡与全局额外清零雷达（2026-12-18）**
   - **套餐月度周期（`CodexSubscriptionCycle`）**：复用 `~/.codex/auth.json` 静默查询 `backend-api/subscriptions`（15 分钟缓存 + 本地磁盘缓存 + 断网 JWT `chatgpt_subscription_active_start` 月度锚点推算兜底），在悬停详情与菜单栏弹窗中展示精确到秒的套餐续期/到期时间与自动续订状态。
   - **官方免费重置卡监控（`CodexResetCreditsInfo`）**：联动 60 秒 RPC `rateLimitResetCredits` 计数与 `backend-api/wham/rate-limit-reset-credits` 接口（5 分钟缓存，计数变化立即穿透刷新），实时感知后台发放的免费手动重置卡张数与最早过期时间。
   - **Tibo 全局额外清零雷达（`CodexGlobalResetRadarInfo`）**：对接公开重置雷达 `whenreset.uk/api/radar.json`（10 分钟静默缓存，手动点刷新按钮立即强制同步），完整移植 12 小时确认高亮窗口（`confirmed`）、官方明确预告（`announced`）、24 小时内新鲜动态信号（`signal`）及历史重置间隔 25% / 50% 分位预测模型。
   - **零打扰原则**：严格遵循无弹窗设计，所有重置卡到账与全局清零状态均在桌面卡片内通过语义胶囊与色彩变化静默呈现，不触发系统通知弹窗。
3. **Codex 卡片极简视觉蒸馏（UI Distillation）**
   - 保持与上方 `Gemini` / `Claude` 卡片完全统一的视觉语法与紧凑呼吸感（单分割线、零重复百分比、零冗余图标）：
     - 圆环右侧仅保留两行简明键值：**`周` → `4d 0h`**（固定周配额重置倒计时）、**`额外重置` → `预计 MM/dd`**（常态静默预测；一旦重置卡到账或官方宣布全局重置，右上角胶囊与该行自动切换为亮绿色高亮提示）。
     - 底栏精简为 `● [执行中] gpt-6.3-astra [High]   思考 X%`，将低频详情（完整重置时刻、月度账单到期日、历史重置统计、响应 ID 核验明细）全部收纳进鼠标悬停 Tooltip 中。

---

### 2026-12-24 — 新增多设备移动硬盘离线全量双向同步（支持跨多天/多周不定期同步）

1. **需求背景**
   - 公司 Mac 与家里 Mac 因公司网络隔离无法直连，且移动硬盘并非每天携带（可能间隔多天甚至数周才插一次），需要实现零外网依赖、支持任意时间跨度集中合并、且拔掉硬盘后不丢失另一台设备数据的 Token 统计统一方案。
2. **核心架构（`Sources/TokenHistoryService.swift`）**
   - **全量历史会话级 CRDT 账本（绝不漏天、绝不双算）**：
     - 每台 Mac 基于硬件 `IOPlatformUUID` 的 SHA-256 前缀生成固定设备 ID（`mac-<12hex>`，存于 `~/Library/Application Support/com.antigravity.usagewidget/device_identity_v1.json`，支持自定义 `customAlias` 别名，同名主机自动追加 `(本机)` / `(#xxxx)` 区分）。
     - 不采用易丢数据的“仅同步当日差值”，而是按每条会话的跨机唯一键（`agy:<conversation-uuid>` 与 `codex:<rollout-name>`）维护全历史每日 Token 账本，整个全量账本仅数十 KB，即使间隔数周或数月才插一次硬盘也能在 `< 50ms` 内一次性补齐全部历史日期；同时即使本地清理了旧 `.jsonl` 原始大文件，已归档的历史 Token 统计也不会丢失；若两台电脑曾拷贝过相同历史会话文件，按同一 `sessionKey` 取单调最大值幂等去重，绝不重复累加。
   - **插拔即同步 + 本机持久化镜像**：
     - 监听 `NSWorkspace.didMountNotification` / `didUnmountNotification` 并配合 90 秒周期巡检，自动识别 `/Volumes/*/Token statistics /sync/devices/`。
     - 插上硬盘 1.2 秒内自动完成「读取硬盘上其他设备账本 → 合并写入本机 `Application Support/multi_device_ledgers_v1.json` → 将本机最新全量账本及 `SYNC_SUMMARY.json` 写回移动硬盘」（兼容 APFS 原子写与 ExFAT 回退写）。
     - 拔掉移动硬盘后，本机从 `Application Support` 持久化镜像继续完整展示双机合并后的「今日 Token」与「用量日历」（不受 `Library/Caches` 清理工具影响）。
3. **界面展示（`Sources/TokenCalendarView.swift`、`Sources/WidgetView.swift`）**
   - 主桌面小组件卡片保持零额外文字干扰，直接展示合并后的总 Token；
   - 打开「用量日历」面板后，右上角显示多设备同步胶囊（如 `● 已连接 Shield` / `● 已同步 2 台 · Shield`，悬停可查各台设备累计 Token 与会话数），当某一天有多台设备共同产生消耗时，底部详情区与日期悬停自动展示分设备消耗占比。
