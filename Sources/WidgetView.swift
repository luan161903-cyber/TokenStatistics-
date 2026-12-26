import AppKit
import SwiftUI

// MARK: - Native macOS Behind-Window Glass Vibrancy

final class DraggableVisualEffectView: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool {
        // DesktopWidgetPanel handles dragging explicitly via tracking loop so lock state is 100% authoritative.
        if window is DesktopWidgetPanel {
            return false
        }
        return true
    }
}

struct VisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let appearance: NSAppearance?

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = DraggableVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = true
        view.appearance = appearance
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.appearance = appearance
    }
}

// MARK: - Unified Apple Neutral Graphite Glass Surface

struct UnifiedGlassSurface: View {
    let appearanceMode: WidgetAppearanceMode
    var opacity: Double = 1.0

    private var isLight: Bool {
        appearanceMode == .light
    }

    private var effectiveAppearance: NSAppearance? {
        NSAppearance(named: isLight ? .aqua : .darkAqua)
    }

    private var material: NSVisualEffectView.Material {
        isLight ? .popover : .hudWindow
    }

    var body: some View {
        ZStack {
            VisualEffectBackdrop(
                material: material,
                blendingMode: .behindWindow,
                appearance: effectiveAppearance
            )

            switch appearanceMode {
            case .dark:
                // Neutral macOS graphite charcoal (rgba 32,33,38 -> 22,23,27)
                LinearGradient(
                    colors: [
                        Color(red: 32.0 / 255.0, green: 33.0 / 255.0, blue: 38.0 / 255.0).opacity(0.80),
                        Color(red: 22.0 / 255.0, green: 23.0 / 255.0, blue: 27.0 / 255.0).opacity(0.86)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .light:
                // Warm neutral porcelain (rgba 252,252,254 -> 244,245,248)
                LinearGradient(
                    colors: [
                        Color(red: 252.0 / 255.0, green: 252.0 / 255.0, blue: 254.0 / 255.0).opacity(0.82),
                        Color(red: 244.0 / 255.0, green: 245.0 / 255.0, blue: 248.0 / 255.0).opacity(0.78)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .system:
                // Balanced translucent neutral graphite shared identically by left widget & right calendar
                LinearGradient(
                    colors: [
                        Color(red: 28.0 / 255.0, green: 29.0 / 255.0, blue: 34.0 / 255.0).opacity(0.66),
                        Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 25.0 / 255.0).opacity(0.72)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .opacity(opacity)
    }
}

// MARK: - Apple HIG Native Semantic Palette (solid colors, zero neon glow)

enum AppleHIGPalette {
    static func systemGreen(isLight: Bool) -> Color {
        isLight
            ? Color(red: 40.0 / 255.0, green: 205.0 / 255.0, blue: 65.0 / 255.0)  // #28CD41
            : Color(red: 48.0 / 255.0, green: 209.0 / 255.0, blue: 88.0 / 255.0)  // #30D158
    }

    static func systemBlue(isLight: Bool) -> Color {
        isLight
            ? Color(red: 0.0 / 255.0, green: 122.0 / 255.0, blue: 255.0 / 255.0)  // #007AFF
            : Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0) // #0A84FF
    }

    static func systemOrange(isLight: Bool) -> Color {
        isLight
            ? Color(red: 255.0 / 255.0, green: 149.0 / 255.0, blue: 0.0 / 255.0)  // #FF9500
            : Color(red: 255.0 / 255.0, green: 159.0 / 255.0, blue: 10.0 / 255.0) // #FF9F0A
    }

    static func systemRed(isLight: Bool) -> Color {
        isLight
            ? Color(red: 255.0 / 255.0, green: 59.0 / 255.0, blue: 48.0 / 255.0)  // #FF3B30
            : Color(red: 255.0 / 255.0, green: 69.0 / 255.0, blue: 58.0 / 255.0)  // #FF453A
    }

    static func color(for health: QuotaHealth, isLight: Bool) -> Color {
        switch health {
        case .healthy: return systemGreen(isLight: isLight)
        case .warning: return systemOrange(isLight: isLight)
        case .critical: return systemRed(isLight: isLight)
        }
    }

    static func trackColor(isLight: Bool) -> Color {
        isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.11)
    }

    static func badgeInfo(for lowestRemainingRatio: Double, isLight: Bool) -> (text: String, color: Color)? {
        if lowestRemainingRatio < 0.10 {
            return ("告急", systemRed(isLight: isLight))
        }
        if lowestRemainingRatio < 0.20 {
            return ("偏低", systemOrange(isLight: isLight))
        }
        return nil
    }
}

// MARK: - Single-Layer Apple Battery-Style Quota Ring (no dual-ring occlusion, zero glow)

struct SingleQuotaRingView: View {
    let bucket: QuotaBucket?
    let metricMode: MetricDisplayMode
    let isLightSurface: Bool
    var diameter: CGFloat = 90
    var lineWidth: CGFloat = 8.0
    var showCenterLabel: Bool = true
    var heroFontSize: CGFloat = 23

    private var trackColor: Color {
        AppleHIGPalette.trackColor(isLight: isLightSurface)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: lineWidth)
                .frame(width: diameter, height: diameter)

            if let bucket {
                let ratio = bucket.displayedRatio(for: metricMode)
                let stroke = AppleHIGPalette.color(for: bucket.healthLevel, isLight: isLightSurface)

                Circle()
                    .trim(from: 0, to: max(ratio > 0 ? 0.025 : 0, ratio))
                    .stroke(stroke, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: diameter, height: diameter)
                    .animation(.spring(response: 0.5, dampingFraction: 0.85), value: ratio)

                if showCenterLabel {
                    let isException = bucket.healthLevel != .healthy
                    let valueColor = isException ? stroke : Color.primary

                    VStack(spacing: -1) {
                        HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                            Text("\(bucket.displayedPercent(for: metricMode))")
                                .font(.system(size: heroFontSize, weight: .semibold, design: .monospaced))
                                .foregroundStyle(valueColor)
                            Text("%")
                                .font(.system(size: max(8.5, heroFontSize * 0.46), weight: .medium, design: .monospaced))
                                .foregroundStyle(isException ? valueColor.opacity(0.75) : Color.primary.opacity(0.45))
                        }

                        if diameter >= 70 {
                            Text("\(bucket.compactWindowLabel)\(metricMode == .remaining ? "剩" : "用")")
                                .font(.system(size: 9.5, weight: .regular))
                                .foregroundStyle(.primary.opacity(0.48))
                        }
                    }
                }
            }
        }
        .frame(width: diameter + lineWidth, height: diameter + lineWidth)
    }
}

// MARK: - Hover Helper (macro-free for Swift 6 CLT compatibility)

@MainActor
private final class HoverState: ObservableObject {
    @Published var isActive: Bool = false
}

// MARK: - Desktop Widget Root View

struct DesktopWidgetView: View {
    @ObservedObject var service: UsageService
    @ObservedObject var codexMonitor: CodexLiveMonitorService
    @ObservedObject var tokenHistory: TokenHistoryService
    @ObservedObject var settings: WidgetSettings
    let onOpenCalendar: () -> Void
    let onOpenSettingsPopover: () -> Void
    let onHideWidget: () -> Void

    @StateObject private var hoverState = HoverState()

    private var isLightSurface: Bool {
        settings.appearanceMode == .light
    }

    private var effectiveAppearance: NSAppearance? {
        switch settings.appearanceMode {
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        case .system: return NSAppearance(named: .darkAqua)
        }
    }

    private var preferredScheme: ColorScheme? {
        switch settings.appearanceMode {
        case .light: return .light
        case .dark, .system: return .dark
        }
    }

    private var backdropMaterial: NSVisualEffectView.Material {
        switch settings.appearanceMode {
        case .light: return .popover
        case .dark, .system: return .hudWindow
        }
    }

    // Permanent title fixed per user requirement — do not rename on future updates.
    private var headerTitle: String {
        switch settings.platformFilter {
        case .all: return "AI Usage Monitoring"
        case .antigravity: return "Antigravity"
        case .codex: return "Codex"
        }
    }

    private var hasAnyVisibleData: Bool {
        let hasAgy = settings.platformFilter.includes(.antigravity) && !(service.usageData?.groups.isEmpty ?? true)
        let hasCodex = settings.platformFilter.includes(.codex) && !(service.codexData?.groups.isEmpty ?? true)
        return hasAgy || hasCodex
    }

    var body: some View {
        VStack(alignment: .leading, spacing: settings.layoutMode == .compact ? 8 : 10) {
            headerBar

            if let error = service.visibleErrorMessage(for: settings.platformFilter) {
                errorBanner(error)
            }

            if hasAnyVisibleData {
                if settings.layoutMode == .compact {
                    compactMultiPlatformContent
                } else {
                    expandedMultiPlatformContent
                }
            } else if service.isLoading {
                loadingPlaceholder
            } else if service.visibleErrorMessage(for: settings.platformFilter) == nil {
                emptyPlaceholder
            }

            todayTokenFooterBar
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(width: 344)
        .background(surfaceBackground)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(glassSpecularRim)
        .preferredColorScheme(preferredScheme)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.2)) {
                hoverState.isActive = hovering
            }
        }
        .contextMenu {
            Button("Token 用量日历...") { onOpenCalendar() }
            Button("立即刷新用量") {
                service.refreshNow(force: true)
                codexMonitor.refreshNow()
                tokenHistory.refresh(force: true)
            }
            Divider()
            Button("显示全部（Antigravity + Codex）") { settings.platformFilter = .all }
            Button("仅显示 Antigravity") { settings.platformFilter = .antigravity }
            Button("仅显示 Codex") { settings.platformFilter = .codex }
            Divider()
            Button(settings.isPositionLocked ? "解锁桌面位置" : "锁定桌面位置") {
                settings.isPositionLocked.toggle()
            }
            Button(settings.windowLevelMode == .desktop ? "切换为置顶悬浮" : "切换为贴合桌面") {
                settings.windowLevelMode = settings.windowLevelMode == .desktop ? .floating : .desktop
            }
            Button(settings.metricMode == .remaining ? "切换为已用比例" : "切换为剩余配额") {
                settings.metricMode = settings.metricMode == .remaining ? .used : .remaining
            }
            Button(settings.layoutMode == .expanded ? "切换为精简条" : "切换为详细卡片") {
                settings.layoutMode = settings.layoutMode == .expanded ? .compact : .expanded
            }
            Divider()
            Button("深邃磨砂外观") { settings.appearanceMode = .dark }
            Button("纯白磨砂外观") { settings.appearanceMode = .light }
            Button("液态通透外观") { settings.appearanceMode = .system }
            Divider()
            Button("打开设置面板...") { onOpenSettingsPopover() }
            Button(settings.showMenuBarIcon ? "隐藏顶部菜单栏图标" : "显示顶部菜单栏图标") {
                settings.showMenuBarIcon.toggle()
            }
            Button("隐藏桌面小组件") { onHideWidget() }
        }
    }

    // MARK: Surface & Liquid Glass Rim

    @ViewBuilder
    private var surfaceBackground: some View {
        UnifiedGlassSurface(
            appearanceMode: settings.appearanceMode,
            opacity: settings.widgetOpacity
        )
    }

    private var glassSpecularRim: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(
                isLightSurface
                    ? Color.black.opacity(0.08)
                    : Color.white.opacity(settings.appearanceMode == .system ? 0.20 : 0.14),
                lineWidth: 0.75
            )
    }

    // MARK: Header

    private var headerBar: some View {
        HStack(spacing: 6) {
            Text(headerTitle)
                .font(.system(size: 14.5, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(.primary)

            if settings.isPositionLocked && !hoverState.isActive {
                Image(systemName: "lock.fill")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.35))
            }

            if settings.windowLevelMode == .floating && !hoverState.isActive {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            ZStack(alignment: .trailing) {
                quietStatusBadge
                    .opacity(hoverState.isActive || service.isLoading ? 0 : 1)
                    .allowsHitTesting(false)

                hoverToolbar
                    .opacity(hoverState.isActive || service.isLoading ? 1 : 0)
                    .allowsHitTesting(hoverState.isActive || service.isLoading)
            }
            .animation(.easeInOut(duration: 0.16), value: hoverState.isActive || service.isLoading)
        }
        .frame(height: 22)
    }

    private var quietStatusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 5, height: 5)

            Text(quietTimestampText)
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.45))
        }
    }

    private var hoverToolbar: some View {
        HStack(spacing: 4) {
            HeaderIconButton(
                systemName: "arrow.clockwise",
                isActive: false,
                isSpinning: service.isLoading,
                helpText: "立即刷新用量"
            ) {
                service.refreshNow(force: true)
                codexMonitor.refreshNow()
                tokenHistory.refresh(force: true)
            }

            Menu {
                Button {
                    onOpenCalendar()
                } label: {
                    Label("Token 用量日历...", systemImage: "calendar")
                }

                Divider()

                Section("显示平台") {
                    ForEach(PlatformFilterMode.allCases) { mode in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                settings.platformFilter = mode
                            }
                        } label: {
                            if settings.platformFilter == mode {
                                Label(mode.label, systemImage: "checkmark")
                            } else {
                                Text(mode.label)
                            }
                        }
                    }
                }

                Divider()

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        settings.metricMode = settings.metricMode == .remaining ? .used : .remaining
                    }
                } label: {
                    Label(
                        settings.metricMode == .remaining ? "切换为已用比例" : "切换为剩余配额",
                        systemImage: "percent"
                    )
                }

                Button {
                    settings.isPositionLocked.toggle()
                } label: {
                    Label(
                        settings.isPositionLocked ? "解锁位置（允许拖动）" : "锁定当前位置",
                        systemImage: settings.isPositionLocked ? "lock.open" : "lock"
                    )
                }

                Button {
                    settings.windowLevelMode = settings.windowLevelMode == .desktop ? .floating : .desktop
                } label: {
                    Label(
                        settings.windowLevelMode == .desktop ? "置顶悬浮显示" : "恢复贴合桌面",
                        systemImage: settings.windowLevelMode == .desktop ? "pin" : "macwindow.on.rectangle"
                    )
                }

                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        settings.layoutMode = settings.layoutMode == .expanded ? .compact : .expanded
                    }
                } label: {
                    Label(
                        settings.layoutMode == .expanded ? "切换为精简条" : "展开详细卡片",
                        systemImage: settings.layoutMode == .expanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
                    )
                }

                Divider()

                Menu("外观材质") {
                    ForEach(WidgetAppearanceMode.allCases) { mode in
                        Button {
                            settings.appearanceMode = mode
                        } label: {
                            if settings.appearanceMode == mode {
                                Label(mode.label, systemImage: "checkmark")
                            } else {
                                Text(mode.label)
                            }
                        }
                    }
                }

                Divider()

                Button {
                    onOpenSettingsPopover()
                } label: {
                    Label("更多设置...", systemImage: "slider.horizontal.3")
                }

                Button {
                    settings.showMenuBarIcon.toggle()
                } label: {
                    Label(
                        settings.showMenuBarIcon ? "隐藏顶部菜单栏图标" : "显示顶部菜单栏图标",
                        systemImage: "menubar.rectangle"
                    )
                }

                Button {
                    onHideWidget()
                } label: {
                    Label("隐藏桌面小组件", systemImage: "eye.slash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("选项与外观设置")
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(
            Capsule()
                .fill(isLightSurface ? Color.black.opacity(0.06) : Color.white.opacity(0.10))
        )
    }

    // MARK: Expanded Multi-Platform Bento Content

    private var expandedMultiPlatformContent: some View {
        VStack(spacing: 10) {
            if settings.platformFilter.includes(.antigravity),
               let groups = service.usageData?.groups, !groups.isEmpty {
                let columns = groups.count == 1
                    ? [GridItem(.flexible())]
                    : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(groups) { group in
                        BentoGroupTile(
                            group: group,
                            now: service.now,
                            metricMode: settings.metricMode,
                            isLightSurface: isLightSurface,
                            showModelHint: settings.showModelHints
                        )
                    }
                }
            }

            if settings.platformFilter.includes(.codex),
               let codex = service.codexData, !codex.groups.isEmpty {
                VStack(spacing: 8) {
                    ForEach(codex.groups) { group in
                        CodexWideBentoTile(
                            group: group,
                            planBadge: codex.formattedPlanBadge,
                            creditsBalance: codex.creditsBalance,
                            ordinaryUsageAllowed: codex.ordinaryUsageAllowed,
                            subscriptionCycle: codex.subscriptionCycle,
                            resetCredits: codex.resetCredits,
                            globalResetRadar: codex.globalResetRadar,
                            isLocalFallback: codex.isFromLocalSessionFallback,
                            liveExecution: codexMonitor.snapshot,
                            now: service.now,
                            metricMode: settings.metricMode,
                            isLightSurface: isLightSurface
                        )
                    }
                }
            }
        }
    }

    // MARK: Compact Multi-Platform Content

    private var compactMultiPlatformContent: some View {
        VStack(spacing: 7) {
            if settings.platformFilter.includes(.antigravity),
               let groups = service.usageData?.groups, !groups.isEmpty {
                HStack(spacing: 8) {
                    ForEach(groups) { group in
                        CompactRingTile(
                            group: group,
                            now: service.now,
                            metricMode: settings.metricMode,
                            isLightSurface: isLightSurface,
                            platform: .antigravity
                        )
                    }
                }
            }

            if settings.platformFilter.includes(.codex),
               let codex = service.codexData, !codex.groups.isEmpty {
                HStack(spacing: 8) {
                    ForEach(codex.groups) { group in
                        CompactRingTile(
                            group: group,
                            now: service.now,
                            metricMode: settings.metricMode,
                            isLightSurface: isLightSurface,
                            platform: .codex,
                            badge: codex.formattedPlanBadge,
                            codexResetCredits: codex.resetCredits,
                            codexResetRadar: codex.globalResetRadar,
                            codexLiveExecution: codexMonitor.snapshot
                        )
                    }
                }
            }
        }
    }

    // MARK: States

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var loadingPlaceholder: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("正在同步 Antigravity & Codex 实时配额...")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isLightSurface ? Color.black.opacity(0.04) : Color.white.opacity(0.05))
        )
    }

    private var emptyPlaceholder: some View {
        Text("暂无配额分组数据")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.vertical, 16)
    }

    private var todayTokenFooterBar: some View {
        let today = tokenHistory.todayRecord
        let total = today.totalTokens

        return VStack(spacing: 8) {
            Rectangle()
                .fill(isLightSurface ? Color.black.opacity(0.07) : Color.white.opacity(0.08))
                .frame(height: 0.75)

            Button {
                onOpenCalendar()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("今日 Token")
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(.primary.opacity(0.48))

                    MonoTokenText(
                        count: total,
                        numberSize: 13.5,
                        unitSize: 10.5,
                        numberWeight: .semibold,
                        unitWeight: .medium,
                        numberColor: .primary,
                        unitColor: .primary.opacity(0.65)
                    )

                    Spacer(minLength: 4)

                    HStack(spacing: 3) {
                        Text("用量日历")
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(.primary.opacity(0.48))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.38))
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(footerTooltipText(todayTotal: total))
        }
        .padding(.top, 2)
    }

    private func footerTooltipText(todayTotal: Int64) -> String {
        var text = "今日精确总计：\(TokenFormatter.detailed(todayTotal)) tokens · 点击打开用量日历"
        if let sync = tokenHistory.syncStatus, sync.hasMultipleDevices {
            text += "\n已合并 \(sync.deviceCount) 台设备历史账本"
        }
        return text
    }

    private var statusDotColor: Color {
        if service.visibleErrorMessage(for: settings.platformFilter) != nil {
            return AppleHIGPalette.systemOrange(isLight: isLightSurface)
        }
        if service.isLoading { return Color.primary.opacity(0.65) }
        return AppleHIGPalette.systemGreen(isLight: isLightSurface).opacity(0.85)
    }

    private var quietTimestampText: String {
        guard let lastUpdated = service.lastUpdated else { return "同步中" }
        let elapsed = Int(service.now.timeIntervalSince(lastUpdated))
        if elapsed < 15 { return "实时" }
        if elapsed < 60 { return "\(elapsed)s 前" }
        let mins = elapsed / 60
        if mins < 60 { return "\(mins)m 前" }
        return DateFormatters.timeOnly.string(from: lastUpdated)
    }
}

// MARK: - Antigravity Bento Square Tile (Single-Layer Apple Battery Ring)

struct BentoGroupTile: View {
    let group: QuotaGroup
    let now: Date
    let metricMode: MetricDisplayMode
    let isLightSurface: Bool
    let showModelHint: Bool

    private var alertBadge: (text: String, color: Color)? {
        AppleHIGPalette.badgeInfo(for: group.lowestRemainingRatio, isLight: isLightSurface)
    }

    private var isCritical: Bool {
        group.lowestRemainingRatio < 0.10
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 5) {
                Text(group.shortName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                if let badge = alertBadge {
                    Text(badge.text)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(badge.color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(badge.color.opacity(0.15), in: Capsule())
                }
            }

            SingleQuotaRingView(
                bucket: group.mostConstrainedBucket ?? group.primaryRingBucket,
                metricMode: metricMode,
                isLightSurface: isLightSurface,
                diameter: 88,
                lineWidth: 8.0,
                showCenterLabel: true,
                heroFontSize: 22.5
            )
            .padding(.vertical, 2)

            Rectangle()
                .fill(isLightSurface ? Color.black.opacity(0.07) : Color.white.opacity(0.08))
                .frame(height: 0.5)

            VStack(spacing: 5) {
                ForEach(group.orderedBuckets) { bucket in
                    BentoMetricRow(
                        bucket: bucket,
                        now: now,
                        metricMode: metricMode,
                        isLightSurface: isLightSurface
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(isLightSurface ? Color.white.opacity(0.62) : Color.white.opacity(0.065))

                if isCritical {
                    LinearGradient(
                        colors: [
                            AppleHIGPalette.systemRed(isLight: isLightSurface).opacity(0.09),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(
                    isLightSurface ? Color.black.opacity(0.05) : Color.white.opacity(0.08),
                    lineWidth: 0.5
                )
        )
        .help(tileTooltip)
    }

    private var tileTooltip: String {
        var lines: [String] = ["Antigravity · \(group.name)"]
        if showModelHint, let models = group.modelsSummary {
            lines.append("包含模型：\(models)")
        }
        for bucket in group.orderedBuckets {
            let clock = bucket.localResetClockText(now: now).map { "（\($0)）" } ?? ""
            lines.append("\(bucket.windowTitle)：剩余 \(bucket.remainingPercent)% · \(bucket.countdownText(now: now))\(clock)")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Codex Full-Width Bento Tile (Distilled Single-Divider Layout)

struct CodexWideBentoTile: View {
    let group: QuotaGroup
    let planBadge: String?
    let creditsBalance: String?
    let ordinaryUsageAllowed: Bool?
    let subscriptionCycle: CodexSubscriptionCycle?
    let resetCredits: CodexResetCreditsInfo?
    let globalResetRadar: CodexGlobalResetRadarInfo?
    let isLocalFallback: Bool
    let liveExecution: CodexLiveExecutionSnapshot?
    let now: Date
    let metricMode: MetricDisplayMode
    let isLightSurface: Bool

    private var orderedBuckets: [QuotaBucket] {
        group.orderedBuckets
    }

    private var primaryBucket: QuotaBucket? {
        group.mostConstrainedBucket ?? group.primaryRingBucket
    }

    private var topRightBadge: (text: String, color: Color)? {
        let green = AppleHIGPalette.systemGreen(isLight: isLightSurface)
        let blue = AppleHIGPalette.systemBlue(isLight: isLightSurface)
        if let cards = resetCredits, cards.hasAvailableCard {
            return ("重置卡 ×\(cards.availableCount)", green)
        }
        if let radar = globalResetRadar {
            switch radar.mode {
            case .confirmed:
                return ("已全局重置", green)
            case .announced:
                return ("重置预告", blue)
            default:
                break
            }
        }
        return AppleHIGPalette.badgeInfo(for: group.lowestRemainingRatio, isLight: isLightSurface)
    }

    private var isCritical: Bool {
        group.lowestRemainingRatio < 0.10 || liveExecution?.highestSeverity == .critical
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 13) {
                SingleQuotaRingView(
                    bucket: primaryBucket,
                    metricMode: metricMode,
                    isLightSurface: isLightSurface,
                    diameter: 54,
                    lineWidth: 5.5,
                    showCenterLabel: true,
                    heroFontSize: 13.5
                )

                VStack(alignment: .leading, spacing: 5) {
                    // Row 1: Title + Plan + Single Status Pill (mirrors Gemini / Claude header rhythm)
                    HStack(spacing: 6) {
                        Text(group.shortName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let planBadge {
                            Text(planBadge)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.55))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(isLightSurface ? Color.black.opacity(0.06) : Color.white.opacity(0.09))
                                )
                        }

                        if isLocalFallback {
                            Text("缓存")
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundStyle(AppleHIGPalette.systemOrange(isLight: isLightSurface))
                        }

                        Spacer(minLength: 4)

                        if let badge = topRightBadge {
                            Text(badge.text)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(badge.color)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(badge.color.opacity(0.15), in: Capsule())
                        }
                    }

                    // Row 2: Official Fixed Quota Window(s)
                    if orderedBuckets.count == 1, let single = orderedBuckets.first {
                        HStack(spacing: 6) {
                            Text(shortBucketTitle(for: single))
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(.primary.opacity(0.50))

                            Spacer(minLength: 4)

                            Text(fixedResetShortValue(for: single))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.primary.opacity(0.78))
                                .lineLimit(1)
                        }
                    } else {
                        ForEach(orderedBuckets) { bucket in
                            let statusColor = AppleHIGPalette.color(for: bucket.healthLevel, isLight: isLightSurface)
                            HStack(spacing: 6) {
                                Text(shortBucketTitle(for: bucket))
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(.primary.opacity(0.50))

                                Spacer(minLength: 4)

                                Text("\(bucket.displayedPercent(for: metricMode))% · \(bucket.shortCountdownText(now: now))")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(statusColor)
                                    .lineLimit(1)
                            }
                        }
                    }

                    // Row 3: Concise 4-Char Key-Value for Reset Card / Bonus Global Reset
                    bonusResetRow
                }
            }

            if let live = liveExecution {
                Rectangle()
                    .fill(isLightSurface ? Color.black.opacity(0.07) : Color.white.opacity(0.08))
                    .frame(height: 0.5)

                CodexLiveModelStatusRow(live: live, isLightSurface: isLightSurface)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(isLightSurface ? Color.white.opacity(0.62) : Color.white.opacity(0.065))

                if isCritical {
                    LinearGradient(
                        colors: [
                            AppleHIGPalette.systemRed(isLight: isLightSurface).opacity(0.09),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(
                    isLightSurface ? Color.black.opacity(0.05) : Color.white.opacity(0.08),
                    lineWidth: 0.5
                )
        )
        .help(tooltipText)
    }

    @ViewBuilder
    private var bonusResetRow: some View {
        let green = AppleHIGPalette.systemGreen(isLight: isLightSurface)
        let blue = AppleHIGPalette.systemBlue(isLight: isLightSurface)
        let orange = AppleHIGPalette.systemOrange(isLight: isLightSurface)
        let cardCount = resetCredits?.availableCount ?? 0

        if cardCount > 0 {
            HStack(spacing: 6) {
                Text("免费重置")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(green)
                Spacer(minLength: 4)
                let exp = resetCredits?.shortExpiryText.map { " (\($0)止)" } ?? ""
                Text("重置卡 ×\(cardCount) 可用\(exp)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(green)
                    .lineLimit(1)
            }
        } else if let radar = globalResetRadar {
            switch radar.mode {
            case .confirmed:
                HStack(spacing: 6) {
                    Text("额外重置")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(green)
                    Spacer(minLength: 4)
                    Text("官方已全局重置 ✓")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(green)
                        .lineLimit(1)
                }

            case .announced:
                HStack(spacing: 6) {
                    Text("额外重置")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(blue)
                    Spacer(minLength: 4)
                    Text("预告 \(radar.shortTargetDateTimeText ?? "")")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(blue)
                        .lineLimit(1)
                }

            case .signal:
                HStack(spacing: 6) {
                    Text("额外重置")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.primary.opacity(0.50))
                    Spacer(minLength: 4)
                    Text("有新动态 · 待确认")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(orange)
                        .lineLimit(1)
                }

            case .history, .quiet:
                if let day = radar.shortTargetDayText {
                    HStack(spacing: 6) {
                        Text("额外重置")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(.primary.opacity(0.50))
                        Spacer(minLength: 4)
                        Text("预计 \(day)")
                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                            .foregroundStyle(.primary.opacity(0.55))
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private func shortBucketTitle(for bucket: QuotaBucket) -> String {
        bucket.compactWindowLabel
    }

    private func fixedResetShortValue(for bucket: QuotaBucket) -> String {
        bucket.shortCountdownText(now: now)
    }

    private func codexStatusLabel(for bucket: QuotaBucket) -> String {
        switch metricMode {
        case .remaining:
            return bucket.remainingPercent >= 100 ? "满额可用" : "剩余 \(bucket.remainingPercent)%"
        case .used:
            return "已用 \(bucket.usedPercent)%"
        }
    }

    private var tooltipText: String {
        var lines: [String] = ["OpenAI \(group.name)" + (planBadge.map { " (\($0))" } ?? "")]
        for bucket in group.orderedBuckets {
            let clock = bucket.localResetClockText(now: now).map { "（\($0)）" } ?? ""
            lines.append("\(bucket.windowTitle)：剩余 \(bucket.remainingPercent)% · \(bucket.countdownText(now: now))\(clock)")
        }
        if ordinaryUsageAllowed == true && group.lowestRemainingRatio <= 0.005 {
            lines.append("配额状态：当前已用超 99.5%（四舍五入显示 0%），服务端仍允许继续请求")
        }

        lines.append("")
        lines.append("— 重置卡与 Tibo 全局重置雷达 —")
        if let cards = resetCredits {
            if cards.hasAvailableCard {
                let expText = cards.earliestExpiry.map { "（最早到期：\(DateFormatters.yearMonthDayTime.string(from: $0))）" } ?? ""
                lines.append("🎁 官方手动重置卡：可用 \(cards.availableCount) 张\(expText)")
            } else {
                lines.append("官方手动重置卡：0 张（后台每 5 分钟静默监测到账）")
            }
        }
        if let radar = globalResetRadar {
            switch radar.mode {
            case .confirmed:
                lines.append("🎉 全局重置状态：\(radar.headline)")
                if let sum = radar.summary, !sum.isEmpty {
                    lines.append("详情：\(sum)")
                }
            case .announced:
                let dt = radar.primaryTargetDate.map { DateFormatters.yearMonthDayTime.string(from: $0) } ?? "--"
                lines.append("📣 官方预告重置：\(dt)（剩余 \(radar.detailedCountdownText(now: now) ?? "--")）")
                if let sum = radar.summary, !sum.isEmpty {
                    lines.append("预告摘要：\(sum)")
                }
            case .signal:
                lines.append("📡 捕获到候选重置信号：\(radar.headline)")
                if let sum = radar.summary, !sum.isEmpty {
                    lines.append("信号摘要：\(sum)")
                }
            case .history, .quiet:
                lines.append("全局重置雷达：平静期（实时跟踪 @thsottiaux 公告）")
            }
            if let q25 = radar.primaryTargetDate, radar.mode != .announced {
                let q50Text = radar.medianTargetDate.map { " · 中位 \(DateFormatters.monthDayTime.string(from: $0))" } ?? ""
                lines.append("历史间隔统计预测：近期候选 \(DateFormatters.yearMonthDayTime.string(from: q25))（剩 \(radar.detailedCountdownText(now: now) ?? "--")\(q50Text)）")
            }
            if let lastAt = radar.latestCompletedAt {
                let lastTitle = radar.latestCompletedTitle ?? "全局重置"
                lines.append("上次全局重置/发卡：\(DateFormatters.yearMonthDayTime.string(from: lastAt)) · \(lastTitle)（共 \(radar.historicalResetCount) 次历史记录）")
            }
        }

        if let cycle = subscriptionCycle {
            let sourceNote = cycle.isEstimatedFromAnchor ? "（按月度锚点推算）" : ""
            lines.append("套餐月度周期：\(cycle.fullDateText) · 剩余 \(cycle.remainingText(now: now))\(sourceNote)")
        }
        if let creditsBalance, !creditsBalance.isEmpty {
            lines.append("附加 Credits 余额：\(creditsBalance)")
        }
        if isLocalFallback {
            lines.append("来源：本地最近一次会话记录")
        }
        if let live = liveExecution {
            lines.append("")
            lines.append(contentsOf: CodexLiveModelStatusRow.diagnosticLines(for: live, now: now))
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Codex Real-Time Model & Downgrade Status Row

struct CodexLiveModelStatusRow: View {
    let live: CodexLiveExecutionSnapshot
    let isLightSurface: Bool

    private var statusColor: Color {
        switch live.highestSeverity {
        case .critical:
            return AppleHIGPalette.systemRed(isLight: isLightSurface)
        case .warning:
            return AppleHIGPalette.systemOrange(isLight: isLightSurface)
        case .notice, .none:
            if live.isActivelyRunning {
                return AppleHIGPalette.systemBlue(isLight: isLightSurface)
            }
            return AppleHIGPalette.systemGreen(isLight: isLightSurface).opacity(0.88)
        }
    }

    private var isEffortDowngraded: Bool {
        live.anomalies.contains { $0.id == "effort_drop" }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 5.5, height: 5.5)

            if live.isActivelyRunning {
                Text("执行中")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(statusColor)
            }

            Text(live.effectiveModel)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.middle)

            if let effort = live.formattedEffort {
                let effortWarnColor = AppleHIGPalette.systemOrange(isLight: isLightSurface)
                Text(effort)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isEffortDowngraded ? effortWarnColor : Color.primary.opacity(0.62))
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(
                                isEffortDowngraded
                                    ? effortWarnColor.opacity(0.16)
                                    : (isLightSurface ? Color.black.opacity(0.06) : Color.white.opacity(0.09))
                            )
                    )
            }

            Spacer(minLength: 4)

            trailingDiagnosticView
        }
    }

    @ViewBuilder
    private var trailingDiagnosticView: some View {
        if let badge = live.primaryAnomaly, badge.severity >= .warning {
            let pillColor = badge.severity == .critical
                ? AppleHIGPalette.systemRed(isLight: isLightSurface)
                : AppleHIGPalette.systemOrange(isLight: isLightSurface)

            Text(badge.label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(pillColor)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(pillColor.opacity(0.15), in: Capsule())
        } else {
            if let pct = live.reasoningPercentInt {
                Text("思考 \(pct)%")
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.48))
                    .lineLimit(1)
            } else if live.isServerVerified {
                Text("已核验")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.primary.opacity(0.46))
                    .lineLimit(1)
            }
        }
    }

    static func diagnosticLines(for live: CodexLiveExecutionSnapshot, now: Date) -> [String] {
        var lines: [String] = ["— 实时执行模型与降智检测 —"]
        let proj = live.projectName.map { " · 项目 \($0)" } ?? ""
        let role = live.isSubagent ? "（子代理）" : ""
        let elapsed = max(0, Int(now.timeIntervalSince(live.lastActivityAt)))
        let timeDesc: String
        if live.isActivelyRunning {
            timeDesc = "正在执行任务"
        } else if elapsed < 60 {
            timeDesc = "刚刚活跃"
        } else if elapsed < 3600 {
            timeDesc = "\(elapsed / 60) 分钟前活跃"
        } else {
            timeDesc = DateFormatters.monthDayTime.string(from: live.lastActivityAt)
        }
        lines.append("运行状态：\(timeDesc)\(role)\(proj)")

        if let act = live.actualResponseModel {
            let respSuffix = live.lastResponseId.map { " (\($0.suffix(10)))" } ?? ""
            lines.append("服务端回包实测模型：\(act)\(respSuffix)")
        } else if let req = live.requestedModel {
            lines.append("当前请求模型：\(req)（等待首个响应包回传核验）")
        }

        let reqEffort = live.reasoningEffort ?? "未知"
        let cfgDesc: String
        if let cm = live.configuredModel {
            cfgDesc = "（全局默认：\(cm) · \(live.configuredEffort ?? "--")）"
        } else {
            cfgDesc = ""
        }
        lines.append("思考档位：\(reqEffort)\(cfgDesc)")

        if live.turnOutputTokens > 0 {
            let pct = String(format: "%.1f%%", (live.reasoningRatio ?? 0) * 100.0)
            lines.append("本轮思考占比：\(TokenFormatter.detailed(live.turnReasoningTokens)) / \(TokenFormatter.detailed(live.turnOutputTokens)) tokens (\(pct)) · \(live.turnAPICalls) 次请求")
        }

        if live.compactionCount > 0 {
            lines.append("上下文自动压缩：本会话已触发 \(live.compactionCount) 次")
        }

        let warnings = live.anomalies.filter { $0.severity >= .warning }
        if warnings.isEmpty {
            lines.append("降智检测：✓ 未发现服务端换模 (model_reroute) 或档位异常")
        } else {
            for w in warnings {
                lines.append("⚠️ \(w.detail)")
            }
        }
        return lines
    }
}

struct BentoMetricRow: View {
    let bucket: QuotaBucket
    let now: Date
    let metricMode: MetricDisplayMode
    var isLightSurface: Bool = false

    var body: some View {
        let isException = bucket.healthLevel != .healthy
        let dot = AppleHIGPalette.color(for: bucket.healthLevel, isLight: isLightSurface)

        HStack(spacing: 4) {
            Circle()
                .fill(dot)
                .frame(width: 5, height: 5)

            Text(bucket.compactWindowLabel)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.primary.opacity(0.48))
                .frame(width: 17, alignment: .leading)

            Text("\(bucket.displayedPercent(for: metricMode))%")
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(isException ? dot : .primary)

            Spacer(minLength: 2)

            Text(bucket.shortCountdownText(now: now))
                .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.46))
                .lineLimit(1)
        }
    }
}

// MARK: - Compact Ring Tile

struct CompactRingTile: View {
    let group: QuotaGroup
    let now: Date
    let metricMode: MetricDisplayMode
    let isLightSurface: Bool
    var platform: AIPlatform = .antigravity
    var badge: String? = nil
    var codexResetCredits: CodexResetCreditsInfo? = nil
    var codexResetRadar: CodexGlobalResetRadarInfo? = nil
    var codexLiveExecution: CodexLiveExecutionSnapshot? = nil

    var body: some View {
        HStack(spacing: 8) {
            SingleQuotaRingView(
                bucket: group.mostConstrainedBucket ?? group.primaryRingBucket,
                metricMode: metricMode,
                isLightSurface: isLightSurface,
                diameter: 30,
                lineWidth: 3.5,
                showCenterLabel: false
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(group.shortName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 8.5, weight: .regular))
                            .foregroundStyle(.primary.opacity(0.48))
                    }
                    if let cards = codexResetCredits, cards.hasAvailableCard {
                        let g = AppleHIGPalette.systemGreen(isLight: isLightSurface)
                        Text("重置卡×\(cards.availableCount)")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(g)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 0.5)
                            .background(g.opacity(0.16), in: Capsule())
                    } else if let radar = codexResetRadar, radar.isUrgentHighlight {
                        let c = radar.mode == .confirmed
                            ? AppleHIGPalette.systemGreen(isLight: isLightSurface)
                            : AppleHIGPalette.systemBlue(isLight: isLightSurface)
                        Text(radar.mode == .confirmed ? "全局已重置" : "重置预告")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(c)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 0.5)
                            .background(c.opacity(0.16), in: Capsule())
                    }
                    if let live = codexLiveExecution {
                        Text(CodexLiveExecutionSnapshot.shortModelName(live.effectiveModel))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(.primary.opacity(0.62))
                            .lineLimit(1)
                        if let alert = live.primaryAnomaly, alert.severity >= .warning {
                            let c = alert.severity == .critical
                                ? AppleHIGPalette.systemRed(isLight: isLightSurface)
                                : AppleHIGPalette.systemOrange(isLight: isLightSurface)
                            Text(alert.label)
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(c)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 0.5)
                                .background(c.opacity(0.15), in: Capsule())
                        }
                    }
                }

                HStack(spacing: 6) {
                    ForEach(group.orderedBuckets) { bucket in
                        let isException = bucket.healthLevel != .healthy
                        HStack(spacing: 2) {
                            Text(bucket.compactWindowLabel)
                                .font(.system(size: 9.5, weight: .regular))
                                .foregroundStyle(.primary.opacity(0.48))
                            Text("\(bucket.displayedPercent(for: metricMode))%")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(isException ? AppleHIGPalette.color(for: bucket.healthLevel, isLight: isLightSurface) : .primary)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isLightSurface ? Color.white.opacity(0.62) : Color.white.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isLightSurface ? Color.black.opacity(0.05) : Color.white.opacity(0.08),
                    lineWidth: 0.5
                )
        )
    }
}

// MARK: - Header Icon Button

struct HeaderIconButton: View {
    let systemName: String
    let isActive: Bool
    var isSpinning: Bool = false
    let helpText: String
    let action: () -> Void

    @StateObject private var hoverState = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isActive ? Color.accentColor : Color.primary.opacity(0.85))
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .animation(
                    isSpinning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                    value: isSpinning
                )
                .frame(width: 20, height: 20)
                .background(
                    Circle()
                        .fill(hoverState.isActive || isActive ? Color.primary.opacity(0.14) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hoverState.isActive = $0 }
    }
}

// MARK: - Detailed Group Card (for Menu Bar Popover)

struct PopoverGroupCardView: View {
    let group: QuotaGroup
    let now: Date
    let metricMode: MetricDisplayMode
    var platform: AIPlatform = .antigravity
    var badge: String? = nil
    var codexSubscriptionCycle: CodexSubscriptionCycle? = nil
    var codexResetCredits: CodexResetCreditsInfo? = nil
    var codexResetRadar: CodexGlobalResetRadarInfo? = nil
    var codexLiveExecution: CodexLiveExecutionSnapshot? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(group.shortName)
                    .font(.system(size: 12.5, weight: .semibold))
                if let badge {
                    Text(badge)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                Spacer()
                if let alert = AppleHIGPalette.badgeInfo(for: group.lowestRemainingRatio, isLight: false) {
                    Text(alert.text)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(alert.color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(alert.color.opacity(0.14), in: Capsule())
                }
            }

            if let models = group.modelsSummary {
                Text(models)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.top, -4)
            }

            ForEach(group.orderedBuckets) { bucket in
                let isException = bucket.healthLevel != .healthy
                let barColor = bucket.healthLevel.tintColor

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(barColor)
                                .frame(width: 5.5, height: 5.5)
                            Text(bucket.windowTitle)
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        Spacer()
                        Text("\(metricMode.shortPrefix) \(bucket.displayedPercent(for: metricMode))%")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isException ? barColor : .primary)
                    }

                    GeometryReader { geo in
                        let ratio = bucket.displayedRatio(for: metricMode)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.10))
                            Capsule()
                                .fill(barColor)
                                .frame(width: max(ratio > 0 ? 5 : 0, geo.size.width * CGFloat(ratio)))
                        }
                    }
                    .frame(height: 5.5)

                    HStack {
                        Text(bucket.countdownText(now: now))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let clock = bucket.localResetClockText(now: now) {
                            Text(clock)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let cards = codexResetCredits {
                HStack {
                    Text("免费重置卡")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if cards.hasAvailableCard {
                        let exp = cards.shortExpiryText.map { " · \($0)到期" } ?? ""
                        Text("\(cards.availableCount) 张可用\(exp)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(red: 0.188, green: 0.820, blue: 0.345))
                    } else {
                        Text("暂无可用 (0 张)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 1)
            }

            if let radar = codexResetRadar {
                HStack {
                    Text("官方额外重置")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    switch radar.mode {
                    case .confirmed:
                        Text("官方刚宣布全局重置 ✓")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.188, green: 0.820, blue: 0.345))
                    case .announced:
                        Text("已预告 \(radar.shortTargetDateTimeText ?? "") 重置")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(red: 0.039, green: 0.518, blue: 1.0))
                    case .signal:
                        Text("捕获新动态 · 待官方确认")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.orange)
                    case .history, .quiet:
                        if let day = radar.shortTargetDayText {
                            Text("暂无公告 · 历史推算约 \(day)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.primary.opacity(0.82))
                        } else {
                            Text("暂无新重置公告")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let cycle = codexSubscriptionCycle {
                HStack {
                    Text(cycle.cycleRowTitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(cycle.shortDateText) (\(cycle.compactDayCountText(now: now)))")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.82))
                }
                .padding(.top, 1)
            }

            if let live = codexLiveExecution {
                Divider()
                CodexLiveModelStatusRow(live: live, isLightSurface: false)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Reusable Settings Controls Form

struct SettingsControlsView: View {
    @ObservedObject var settings: WidgetSettings
    @ObservedObject var launchAgent: LaunchAgentManager
    let onResetPosition: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("显示桌面小组件", isOn: $settings.showDesktopWidget)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))

            Toggle("显示顶部菜单栏图标", isOn: $settings.showMenuBarIcon)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))

            HStack {
                Text("显示平台")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.platformFilter) {
                    ForEach(PlatformFilterMode.allCases) { mode in
                        Text(mode.compactLabel).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                .controlSize(.small)
            }

            HStack {
                Text("桌面层级")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.windowLevelMode) {
                    ForEach(WindowLevelMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                .controlSize(.small)
            }

            HStack {
                Text("数值口径")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.metricMode) {
                    ForEach(MetricDisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                .controlSize(.small)
            }

            HStack {
                Text("卡片样式")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.layoutMode) {
                    ForEach(WidgetLayoutMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                .controlSize(.small)
            }

            HStack {
                Text("外观材质")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.appearanceMode) {
                    ForEach(WidgetAppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 120)
                .controlSize(.small)
            }

            HStack {
                Text("菜单栏样式")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.menuBarStyle) {
                    ForEach(MenuBarDisplayStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 120)
                .controlSize(.small)
            }
            .disabled(!settings.showMenuBarIcon)
            .opacity(settings.showMenuBarIcon ? 1.0 : 0.45)

            HStack {
                Text("刷新频率")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $settings.refreshIntervalSeconds) {
                    Text("每 30 秒").tag(30)
                    Text("每 1 分钟").tag(60)
                    Text("每 2 分钟").tag(120)
                    Text("每 5 分钟").tag(300)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(width: 120)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Text("背景不透明度")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Slider(value: $settings.widgetOpacity, in: 0.65...1.0, step: 0.05)
                    .controlSize(.small)
                Text("\(Int((settings.widgetOpacity * 100).rounded()))%")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }

            Toggle("锁定桌面位置（防误拖）", isOn: $settings.isPositionLocked)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 12))

            Toggle("登录时自动启动", isOn: Binding(
                get: { launchAgent.isEnabled },
                set: { launchAgent.setEnabled($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 12))

            Divider()
                .padding(.top, 2)

            HStack {
                Button("重置桌面位置") {
                    onResetPosition()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))

                Spacer()

                Button("退出插件") {
                    onQuit()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}

// MARK: - Notch-Safe Floating Settings Panel View (opens beside the widget)

struct FloatingSettingsRootView: View {
    @ObservedObject var service: UsageService
    @ObservedObject var settings: WidgetSettings
    @ObservedObject var launchAgent: LaunchAgentManager
    let onResetPosition: () -> Void
    let onClose: () -> Void
    let onQuit: () -> Void

    private var isLight: Bool {
        settings.appearanceMode == .light
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("小组件设置")
                        .font(.system(size: 14, weight: .semibold))
                    Text(service.lastUpdatedText)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    service.refreshNow(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("立即刷新")

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("关闭设置（Esc）")
            }

            Divider()

            SettingsControlsView(
                settings: settings,
                launchAgent: launchAgent,
                onResetPosition: onResetPosition,
                onQuit: onQuit
            )
        }
        .padding(16)
        .frame(width: 332)
        .background(
            UnifiedGlassSurface(
                appearanceMode: settings.appearanceMode,
                opacity: settings.widgetOpacity
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.14),
                    lineWidth: 0.75
                )
        )
        .preferredColorScheme(isLight ? .light : .dark)
    }
}

// MARK: - Compact 2-Tab Menu Bar Popover View (MacBook Air 13" Safe Height)

@MainActor
private final class PopoverTabState: ObservableObject {
    @Published var selectedTab: Int = 0
}

struct MenuBarPopoverView: View {
    @ObservedObject var service: UsageService
    @ObservedObject var codexMonitor: CodexLiveMonitorService
    @ObservedObject var tokenHistory: TokenHistoryService
    @ObservedObject var settings: WidgetSettings
    @ObservedObject var launchAgent: LaunchAgentManager
    let onOpenCalendar: () -> Void
    let onResetPosition: () -> Void
    let onQuit: () -> Void

    @StateObject private var tabState = PopoverTabState()

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("AI Usage Monitoring")
                        .font(.system(size: 14, weight: .semibold))
                    Text(service.lastUpdatedText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    onOpenCalendar()
                } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("打开 Token 用量日历")

                Button {
                    service.refreshNow(force: true)
                    codexMonitor.refreshNow()
                    tokenHistory.refresh(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(service.isLoading)
            }

            Picker("", selection: $tabState.selectedTab) {
                Text("实时配额").tag(0)
                Text("偏好设置").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            if tabState.selectedTab == 0 {
                if let error = service.visibleErrorMessage(for: .all) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                }

                ScrollView {
                    VStack(spacing: 8) {
                        if let groups = service.usageData?.groups, !groups.isEmpty {
                            ForEach(groups) { group in
                                PopoverGroupCardView(
                                    group: group,
                                    now: service.now,
                                    metricMode: settings.metricMode,
                                    platform: .antigravity
                                )
                            }
                        }

                        if let codex = service.codexData, !codex.groups.isEmpty {
                            ForEach(codex.groups) { group in
                                PopoverGroupCardView(
                                    group: group,
                                    now: service.now,
                                    metricMode: settings.metricMode,
                                    platform: .codex,
                                    badge: codex.formattedPlanBadge,
                                    codexSubscriptionCycle: codex.subscriptionCycle,
                                    codexResetCredits: codex.resetCredits,
                                    codexResetRadar: codex.globalResetRadar,
                                    codexLiveExecution: codexMonitor.snapshot
                                )
                            }
                        }
                    }
                }
                .frame(maxHeight: 330)
            } else {
                SettingsControlsView(
                    settings: settings,
                    launchAgent: launchAgent,
                    onResetPosition: onResetPosition,
                    onQuit: onQuit
                )
            }
        }
        .padding(14)
        .frame(width: 336)
    }
}
