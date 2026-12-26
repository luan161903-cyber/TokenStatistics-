import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSObject {
    private let service: UsageService
    private let codexMonitor: CodexLiveMonitorService
    private let tokenHistory: TokenHistoryService
    private let settings: WidgetSettings
    private let launchAgent: LaunchAgentManager
    private let onOpenCalendar: () -> Void
    private let onOpenFloatingSettings: () -> Void
    private let onResetPosition: () -> Void
    private let onQuit: () -> Void

    private var statusItem: NSStatusItem?
    private let popover: NSPopover
    private var cancellables = Set<AnyCancellable>()

    init(
        service: UsageService,
        codexMonitor: CodexLiveMonitorService,
        tokenHistory: TokenHistoryService,
        settings: WidgetSettings,
        launchAgent: LaunchAgentManager,
        onOpenCalendar: @escaping () -> Void,
        onOpenFloatingSettings: @escaping () -> Void,
        onResetPosition: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.service = service
        self.codexMonitor = codexMonitor
        self.tokenHistory = tokenHistory
        self.settings = settings
        self.launchAgent = launchAgent
        self.onOpenCalendar = onOpenCalendar
        self.onOpenFloatingSettings = onOpenFloatingSettings
        self.onResetPosition = onResetPosition
        self.onQuit = onQuit

        self.popover = NSPopover()
        super.init()

        configurePopover()
        applyMenuBarVisibility(settings.showMenuBarIcon)
        bindUpdates()
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        let contentView = MenuBarPopoverView(
            service: service,
            codexMonitor: codexMonitor,
            tokenHistory: tokenHistory,
            settings: settings,
            launchAgent: launchAgent,
            onOpenCalendar: { [weak self] in
                self?.popover.performClose(nil)
                self?.onOpenCalendar()
            },
            onResetPosition: onResetPosition,
            onQuit: onQuit
        )
        popover.contentViewController = NSHostingController(rootView: contentView)
    }

    private func applyMenuBarVisibility(_ isVisible: Bool) {
        if isVisible {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                self.statusItem = item
                configureStatusButton(for: item)
            }
            updateStatusItemTitle()
        } else {
            if popover.isShown {
                popover.performClose(nil)
            }
            if let item = statusItem {
                item.isVisible = false
                NSStatusBar.system.removeStatusItem(item)
                self.statusItem = nil
            }
        }
    }

    private func configureStatusButton(for item: NSStatusItem) {
        guard let button = item.button else { return }
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        if let symbol = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "AI Usage") {
            let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
            button.image = symbol.withSymbolConfiguration(config)
        }
    }

    private func bindUpdates() {
        settings.$showMenuBarIcon
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] isVisible in
                self?.applyMenuBarVisibility(isVisible)
            }
            .store(in: &cancellables)
        Publishers.CombineLatest4(
            service.$usageData,
            service.$codexData,
            settings.$menuBarStyle,
            settings.$metricMode
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateStatusItemTitle()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest3(
            settings.$platformFilter,
            service.$antigravityError,
            service.$codexError
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _ in
            self?.updateStatusItemTitle()
        }
        .store(in: &cancellables)
    }

    private func activeGroups() -> [(platform: AIPlatform, group: QuotaGroup)] {
        var result: [(AIPlatform, QuotaGroup)] = []
        if settings.platformFilter.includes(.antigravity), let agy = service.usageData?.groups {
            for g in agy { result.append((.antigravity, g)) }
        }
        if settings.platformFilter.includes(.codex), let cdx = service.codexData?.groups {
            for g in cdx { result.append((.codex, g)) }
        }
        return result
    }

    private func updateStatusItemTitle() {
        guard let button = statusItem?.button else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        let active = activeGroups()

        switch settings.menuBarStyle {
        case .iconOnly:
            button.attributedTitle = NSAttributedString(string: "")
            button.toolTip = buildTooltip()
            return

        case .lowest:
            let text: String
            let allBuckets = active.flatMap { $0.group.buckets }
            if let mostConstrained = allBuckets.min(by: { $0.remainingRatio < $1.remainingRatio }) {
                let pct = mostConstrained.displayedPercent(for: settings.metricMode)
                text = " \(pct)%"
            } else if service.visibleErrorMessage(for: settings.platformFilter) != nil {
                text = " !"
            } else {
                text = " …"
            }
            button.attributedTitle = NSAttributedString(string: text, attributes: [.font: font])

        case .summary:
            // Compact MacBook Air notch-friendly format: e.g. " G80 C7 X100"
            let text: String
            if !active.isEmpty {
                let tokens: [String] = active.compactMap { item in
                    guard let worst = item.group.mostConstrainedBucket else { return nil }
                    let pct = worst.displayedPercent(for: settings.metricMode)
                    return "\(item.group.shortCode)\(pct)"
                }
                text = tokens.isEmpty ? " --" : " " + tokens.joined(separator: " ")
            } else if service.visibleErrorMessage(for: settings.platformFilter) != nil {
                text = " !"
            } else {
                text = " …"
            }
            button.attributedTitle = NSAttributedString(string: text, attributes: [.font: font])
        }

        button.toolTip = buildTooltip()
    }

    private func buildTooltip() -> String {
        var lines: [String] = ["AI 实时配额监控"]
        if let groups = service.usageData?.groups, !groups.isEmpty {
            lines.append("— Antigravity —")
            for group in groups {
                let summary = group.orderedBuckets.map {
                    "\($0.compactWindowLabel): 剩\($0.remainingPercent)%"
                }.joined(separator: " | ")
                lines.append("  \(group.shortName): \(summary)")
            }
        }
        if let codex = service.codexData, !codex.groups.isEmpty {
            let plan = codex.formattedPlanBadge.map { " (\($0))" } ?? ""
            lines.append("— Codex\(plan) —")
            for group in codex.groups {
                let summary = group.orderedBuckets.map {
                    "\($0.compactWindowLabel): 剩\($0.remainingPercent)%"
                }.joined(separator: " | ")
                lines.append("  \(group.shortName): \(summary)")
            }
            if let cards = codex.resetCredits, cards.hasAvailableCard {
                lines.append("  重置卡: 可用 ×\(cards.availableCount) 张")
            }
            if let radar = codex.globalResetRadar {
                switch radar.mode {
                case .confirmed:
                    lines.append("  重置雷达: \(radar.headline) ✓")
                case .announced:
                    lines.append("  重置预告: \(radar.shortTargetDateTimeText ?? "--")")
                default:
                    if let day = radar.shortTargetDayText, let cd = radar.compactCountdownText(now: service.now) {
                        lines.append("  重置雷达: 预计 ~\(day) (约 \(cd))")
                    }
                }
            }
            if let cycle = codex.subscriptionCycle {
                lines.append("  套餐重置: \(cycle.shortDateText) (剩 \(cycle.remainingText(now: service.now)))")
            }
            if let live = codexMonitor.snapshot {
                let effort = live.formattedEffort.map { " · \($0)" } ?? ""
                let stateTag = live.isActivelyRunning ? "执行中" : "实测"
                let warnTag = live.primaryAnomaly.map { " [\($0.label)]" } ?? ""
                lines.append("  \(stateTag)模型: \(live.effectiveModel)\(effort)\(warnTag)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Detects if the status item is currently obscured by the MacBook camera notch
    /// (the gap between `auxiliaryTopLeftArea` and `auxiliaryTopRightArea`).
    private func isStatusButtonBlockedByNotch(_ button: NSStatusBarButton) -> Bool {
        guard let win = button.window, let screen = win.screen ?? NSScreen.main else {
            return true
        }
        let winFrame = win.frame
        if winFrame.width < 4 {
            return true
        }
        if let leftSafe = screen.auxiliaryTopLeftArea,
           let rightSafe = screen.auxiliaryTopRightArea {
            let notchMinX = leftSafe.maxX
            let notchMaxX = rightSafe.minX
            if notchMaxX > notchMinX {
                // If button sits inside or overlaps the camera notch zone
                if winFrame.maxX > notchMinX && winFrame.minX < notchMaxX {
                    return true
                }
            }
        }
        return false
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        if event.type == .rightMouseUp {
            showQuickContextMenu(for: sender)
        } else {
            togglePopover()
        }
    }

    func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }

        // On notched MacBook Air/Pro, if the menu bar item is pushed behind the camera notch,
        // open the notch-safe floating settings panel instead of a clipped popover.
        if isStatusButtonBlockedByNotch(button) {
            onOpenFloatingSettings()
            return
        }

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showQuickContextMenu(for button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Token 用量日历...", action: #selector(menuOpenCalendar), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "立即刷新所有平台", action: #selector(menuRefresh), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "打开设置面板...", action: #selector(menuOpenSettings), keyEquivalent: ","))
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "显示全部（Antigravity + Codex）", action: #selector(menuShowAll), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "仅显示 Antigravity", action: #selector(menuShowAgy), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "仅显示 Codex", action: #selector(menuShowCodex), keyEquivalent: ""))
        menu.addItem(.separator())

        let toggleWidgetTitle = settings.showDesktopWidget ? "隐藏桌面小组件" : "显示桌面小组件"
        menu.addItem(NSMenuItem(title: toggleWidgetTitle, action: #selector(menuToggleWidget), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "隐藏顶部菜单栏图标", action: #selector(menuHideMenuBarIcon), keyEquivalent: ""))

        let togglePinTitle = settings.windowLevelMode == .desktop ? "切换为置顶悬浮" : "切换为贴合桌面"
        menu.addItem(NSMenuItem(title: togglePinTitle, action: #selector(menuTogglePin), keyEquivalent: ""))

        let toggleLockTitle = settings.isPositionLocked ? "解锁桌面位置" : "锁定桌面位置"
        menu.addItem(NSMenuItem(title: toggleLockTitle, action: #selector(menuToggleLock), keyEquivalent: ""))

        menu.addItem(NSMenuItem(title: "重置桌面位置", action: #selector(menuResetPosition), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出插件", action: #selector(menuQuit), keyEquivalent: "q"))

        for item in menu.items {
            item.target = self
        }
        statusItem?.menu = menu
        button.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func menuRefresh() {
        service.refreshNow(force: true)
        codexMonitor.refreshNow()
        tokenHistory.refresh()
    }
    @objc private func menuOpenCalendar() { onOpenCalendar() }
    @objc private func menuOpenSettings() { onOpenFloatingSettings() }
    @objc private func menuShowAll() { settings.platformFilter = .all }
    @objc private func menuShowAgy() { settings.platformFilter = .antigravity }
    @objc private func menuShowCodex() { settings.platformFilter = .codex }
    @objc private func menuToggleWidget() { settings.showDesktopWidget.toggle() }
    @objc private func menuHideMenuBarIcon() { settings.showMenuBarIcon = false }
    @objc private func menuTogglePin() {
        settings.windowLevelMode = settings.windowLevelMode == .desktop ? .floating : .desktop
    }
    @objc private func menuToggleLock() { settings.isPositionLocked.toggle() }
    @objc private func menuResetPosition() { onResetPosition() }
    @objc private func menuQuit() { onQuit() }
}
