# TokenStatistics (AI Usage Monitoring)

<p align="center">
  <strong>原生 macOS AI 配额与 Token 用量桌面小组件</strong><br />
  实时监控 Antigravity 与 OpenAI Codex 的滚动配额、每日 Token 热力日历、模型防降智状态与多设备离线汇总。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Platform-macOS%2013.0%2B-black?style=flat-square&logo=apple" alt="macOS 13.0+" />
  <img src="https://img.shields.io/badge/Language-Swift%20%2F%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift / SwiftUI" />
  <img src="https://img.shields.io/badge/Build-Zero%20Xcode%20Required-2ea44f?style=flat-square" alt="Zero Xcode Required" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

---

## 核心特性

### 1. 多平台实时配额监控
- **Antigravity**：通过官方 CLI (`agy usage --json`) 实时获取 Gemini 与 Claude 分组的 5 小时滚动配额、每周配额及精确重置倒计时。
- **OpenAI Codex**：通过官方 `codex app-server`（`account/rateLimits/read` JSON-RPC）拉取 5 小时 / 每周 / 30 天配额与套餐月度周期，并支持本地会话日志兜底。
- **官方免费重置卡与重置雷达**：静默监测 Codex 免费手动重置卡（`rate-limit-reset-credits`）到账状态与全员额外清零窗口预测，仅在卡片内柔和提示，不打扰工作流。
- 支持一键在「全部 / Antigravity / Codex」视图间切换，并支持「剩余 % / 已用 %」双口径展示。

### 2. 每日 Token 热力日历与多设备离线同步
- **本地增量统计**：自动扫描本机 Antigravity 与 Codex 历史会话日志，按天生成月度 Token 消耗热力图，悬停即可查看精确到个位的 Input / Cached / Output 分项明细。
- **多设备离线双向合并**：基于会话级唯一键实现幂等 CRDT 账本合并，支持通过移动硬盘在多台 Mac 间零外网双向同步，拔掉硬盘后本机仍完整保留合并后的全部历史统计与分设备占比。

### 3. Codex 实时执行模型核验与防降智监测
- 以字节偏移方式轻量级增量追踪本地会话流，对超大日志文件依然保持极低 CPU 与内存占用。
- 自动比对请求模型、默认配置与服务端实际回包模型，实时捕捉 `model_reroute` / `safety_buffering` 重路由、思考档位（`reasoning_effort`）降档、高档位低思考占比以及长会话上下文自动压缩次数。

### 4. 原生 Apple Bento 桌面体验
- **三套玻璃外观**：深邃磨砂 / 纯白磨砂 / 液态通透，344pt 宽度精准对齐 macOS 原生桌面小组件网格。
- **双桌面层级**：支持「贴合桌面壁纸层」（跨所有虚拟桌面可见，不遮挡工作窗口）与「置顶悬浮」自由切换，支持位置锁定防误拖。
- **双形态 + 菜单栏联动**：支持「详细卡片 / 精简条」切换，顶部菜单栏状态图标可按需开启或彻底隐藏（内置防全隐保护），支持开机自启并兼容刘海屏侧边弹出。

---

## 环境要求

- **系统**：macOS 13.0 (Ventura) 及以上
- **编译环境**：仅需 Xcode Command Line Tools（`swiftc`），**无需安装完整 Xcode**
  ```bash
  xcode-select --install
  ```
- **数据源 CLI**（按需安装其一或全部）：
  - **Antigravity CLI (`agy`)**：
    ```bash
    curl -fsSL https://antigravity.google/cli/install.sh | bash
    agy usage --json
    ```
  - **OpenAI Codex CLI (`codex`)**：安装并完成登录后即可自动识别（若安装于非标准 PATH，建议软链至 `~/.local/bin/codex`）。

---

## 快速开始

```bash
# 1. 克隆仓库
git clone https://github.com/luan161903-cyber/TokenStatistics-.git
cd TokenStatistics-

# 2. 编译并安装到 /Applications/Antigravity Usage.app
bash scripts/build.sh --install

# 3. 启动应用
open "/Applications/Antigravity Usage.app"
```

如果仅需在当前目录构建产物而不安装到 `/Applications`：

```bash
bash scripts/build.sh
```

> 首次启动后，可通过小组件右上角 `⋯` 菜单调整外观、切换显示平台、锁定桌面位置、开关顶部菜单栏图标或启用开机自启动。

---

## 目录结构

```text
.
├── Sources/
│   ├── main.swift                         # 程序入口与 --sync-once 同步支持
│   ├── AppDelegate.swift                  # 生命周期、单实例保护与模块编排
│   ├── Models.swift                       # 配额/周期数据模型与持久化偏好设置
│   ├── UsageService.swift                 # Antigravity & Codex 配额、周期与重置雷达服务
│   ├── CodexLiveMonitorService.swift      # Codex 实时模型核验与防降智监控引擎
│   ├── TokenHistoryService.swift          # 本地 Token 统计与多设备离线双向合并账本
│   ├── WidgetView.swift                   # 桌面小组件与菜单栏控制中心 SwiftUI 视图
│   ├── TokenCalendarView.swift            # 月度 Token 热力日历与分设备明细视图
│   ├── TokenCalendarPanelController.swift # 日历侧边浮动面板控制器
│   ├── DesktopWidgetWindow.swift          # 桌面壁纸层 / 悬浮层无边框 NSPanel
│   ├── SettingsPanelController.swift      # 独立设置面板控制器
│   ├── MenuBarController.swift            # 顶部菜单栏状态项与动态显隐管理
│   └── LaunchAgentManager.swift           # LaunchAgent 登录自启动管理
├── scripts/
│   ├── build.sh                           # 一键编译、生成图标、Ad-hoc 签名与安装脚本
│   └── make_icon.swift                    # 原生 .icns 图标生成器
├── AGENT_SETUP_GUIDE.md                   # 跨设备部署指引与迭代日志
└── LICENSE                                # MIT 开源协议
```

---

## 隐私与本地优先

- **纯本地运行**：所有会话日志解析、Token 统计与缓存均在本机完成，**不会读取或上传任何提示词、对话内容或源代码**。
- **零外部追踪**：除读取你本机已登录 CLI 的配额接口与公开重置雷达外，不向任何第三方统计服务器上报个人数据。

---

## Roadmap

- [x] Antigravity & OpenAI Codex 双平台实时配额监控
- [x] 每日 Token 消耗热力日历与明细拆分
- [x] Codex 实时执行模型核验与防降智监控
- [x] 多台 Mac 离线全量 CRDT 双向同步
- [ ] 支持更多 AI 编程工具（Claude Code / Cursor / Gemini CLI 等）
- [ ] 脱敏汇总上报与全球 Token 用量排行榜社区（Opt-in）

---

## License

本项目基于 [MIT License](LICENSE) 开源。
