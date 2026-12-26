import Foundation
import SwiftUI

// MARK: - Platform Identifier

enum AIPlatform: String, CaseIterable, Identifiable, Codable, Sendable {
    case antigravity
    case codex

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .codex: return "Codex"
        }
    }

    var shortLabel: String {
        switch self {
        case .antigravity: return "AGY"
        case .codex: return "Codex"
        }
    }
}

enum PlatformFilterMode: String, CaseIterable, Identifiable {
    case all
    case antigravity
    case codex

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "全部"
        case .antigravity: return "Antigravity"
        case .codex: return "Codex"
        }
    }

    var compactLabel: String {
        switch self {
        case .all: return "全部"
        case .antigravity: return "AGY"
        case .codex: return "Codex"
        }
    }

    var next: PlatformFilterMode {
        switch self {
        case .all: return .antigravity
        case .antigravity: return .codex
        case .codex: return .all
        }
    }

    func includes(_ platform: AIPlatform) -> Bool {
        switch self {
        case .all: return true
        case .antigravity: return platform == .antigravity
        case .codex: return platform == .codex
        }
    }
}

// MARK: - JSON Decoding Models for `agy usage --json`

struct AgyUsageEnvelope: Codable, Sendable {
    let conversationId: String?
    let status: String?
    let response: String?
    let command: AgyCommandPayload?

    enum CodingKeys: String, CodingKey {
        case conversationId = "conversation_id"
        case status
        case response
        case command
    }
}

struct AgyCommandPayload: Codable, Sendable {
    let name: String?
    let data: UsageData?
}

struct UsageData: Codable, Sendable, Equatable {
    let description: String?
    let groups: [QuotaGroup]
}

// MARK: - JSON Decoding Models for `codex app-server` (`account/rateLimits/read`)

struct CodexRateLimitsRPCResponse: Codable, Sendable {
    let id: Int?
    let result: CodexRateLimitsResult?
}

struct CodexRPCRateLimitResetCredits: Codable, Sendable {
    let availableCount: Int?
}

struct CodexRateLimitsResult: Codable, Sendable {
    let ordinaryUsageAllowed: Bool?
    let rateLimits: CodexRateLimitPool?
    let rateLimitsByLimitId: [String: CodexRateLimitPool]?
    let rateLimitResetCredits: CodexRPCRateLimitResetCredits?
}

struct CodexRateLimitPool: Codable, Sendable {
    let limitId: String?
    let limitName: String?
    let primary: CodexRateLimitWindow?
    let secondary: CodexRateLimitWindow?
    let credits: CodexCreditsInfo?
    let spendControlReached: Bool?
    let planType: String?

    enum CodingKeys: String, CodingKey {
        case limitId
        case limitName
        case primary
        case secondary
        case credits
        case spendControlReached
        case planType
        case limitIdSnake = "limit_id"
        case limitNameSnake = "limit_name"
        case spendControlReachedSnake = "spend_control_reached"
        case planTypeSnake = "plan_type"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.limitId = try c.decodeIfPresent(String.self, forKey: .limitId)
            ?? c.decodeIfPresent(String.self, forKey: .limitIdSnake)
        self.limitName = try c.decodeIfPresent(String.self, forKey: .limitName)
            ?? c.decodeIfPresent(String.self, forKey: .limitNameSnake)
        self.primary = try c.decodeIfPresent(CodexRateLimitWindow.self, forKey: .primary)
        self.secondary = try c.decodeIfPresent(CodexRateLimitWindow.self, forKey: .secondary)
        self.credits = try c.decodeIfPresent(CodexCreditsInfo.self, forKey: .credits)
        self.spendControlReached = try c.decodeIfPresent(Bool.self, forKey: .spendControlReached)
            ?? c.decodeIfPresent(Bool.self, forKey: .spendControlReachedSnake)
        self.planType = try c.decodeIfPresent(String.self, forKey: .planType)
            ?? c.decodeIfPresent(String.self, forKey: .planTypeSnake)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(limitId, forKey: .limitId)
        try c.encodeIfPresent(limitName, forKey: .limitName)
        try c.encodeIfPresent(primary, forKey: .primary)
        try c.encodeIfPresent(secondary, forKey: .secondary)
        try c.encodeIfPresent(credits, forKey: .credits)
        try c.encodeIfPresent(spendControlReached, forKey: .spendControlReached)
        try c.encodeIfPresent(planType, forKey: .planType)
    }
}

struct CodexRateLimitWindow: Codable, Sendable {
    let usedPercent: Double?
    let windowDurationMins: Int?
    let windowMinutes: Int? // session JSONL fallback field name
    let resetsAt: Double?

    enum CodingKeys: String, CodingKey {
        case usedPercent
        case windowDurationMins
        case resetsAt
        // snake_case fallback keys handled via custom init
        case usedPercentSnake = "used_percent"
        case windowMinutesSnake = "window_minutes"
        case resetsAtSnake = "resets_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.usedPercent = try c.decodeIfPresent(Double.self, forKey: .usedPercent)
            ?? c.decodeIfPresent(Double.self, forKey: .usedPercentSnake)
        self.windowDurationMins = try c.decodeIfPresent(Int.self, forKey: .windowDurationMins)
        self.windowMinutes = try c.decodeIfPresent(Int.self, forKey: .windowMinutesSnake)
        self.resetsAt = try c.decodeIfPresent(Double.self, forKey: .resetsAt)
            ?? c.decodeIfPresent(Double.self, forKey: .resetsAtSnake)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(usedPercent, forKey: .usedPercent)
        try c.encodeIfPresent(windowDurationMins ?? windowMinutes, forKey: .windowDurationMins)
        try c.encodeIfPresent(resetsAt, forKey: .resetsAt)
    }

    var durationMinutes: Int {
        windowDurationMins ?? windowMinutes ?? 300
    }
}

struct CodexCreditsInfo: Codable, Sendable {
    let hasCredits: Bool?
    let unlimited: Bool?
    let balance: String?

    enum CodingKeys: String, CodingKey {
        case hasCredits
        case unlimited
        case balance
        case hasCreditsSnake = "has_credits"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.hasCredits = try c.decodeIfPresent(Bool.self, forKey: .hasCredits)
            ?? c.decodeIfPresent(Bool.self, forKey: .hasCreditsSnake)
        self.unlimited = try c.decodeIfPresent(Bool.self, forKey: .unlimited)
        self.balance = try c.decodeIfPresent(String.self, forKey: .balance)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(hasCredits, forKey: .hasCredits)
        try c.encodeIfPresent(unlimited, forKey: .unlimited)
        try c.encodeIfPresent(balance, forKey: .balance)
    }
}

struct CodexSubscriptionCycle: Codable, Sendable, Equatable {
    let activeStart: Date?
    let resetAt: Date
    let billingPeriod: String?
    let willRenew: Bool?
    let isEstimatedFromAnchor: Bool

    var shortDateText: String {
        DateFormatters.monthDayTime.string(from: resetAt)
    }

    var shortMonthDayText: String {
        DateFormatters.monthDayOnly.string(from: resetAt)
    }

    var fullDateText: String {
        DateFormatters.yearMonthDayTime.string(from: resetAt)
    }

    /// Self-explanatory label distinguishing auto-renewal vs expiration at cycle end.
    var cycleRowTitle: String {
        if isEstimatedFromAnchor {
            return "预计套餐周期"
        }
        if willRenew == false {
            return "套餐到期时间"
        }
        return "下月套餐续期"
    }

    func compactDayCountText(now: Date) -> String {
        let interval = resetAt.timeIntervalSince(now)
        if interval <= 0 { return "即将到期" }
        let days = Int(interval) / 86400
        let hours = (Int(interval) % 86400) / 3600
        if days > 0 {
            return "\(days)天后"
        } else if hours > 0 {
            return "\(hours)小时后"
        } else {
            return "不足1小时"
        }
    }

    func remainingText(now: Date) -> String {
        let interval = resetAt.timeIntervalSince(now)
        if interval <= 0 {
            return "即将重置"
        }
        let totalSeconds = Int(interval)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        let minutes = (totalSeconds % 3600) / 60

        if days > 0 {
            return "\(days)天 \(hours)小时"
        } else if hours > 0 {
            return "\(hours)小时 \(minutes)分"
        } else if minutes > 0 {
            return "\(minutes)分钟"
        } else {
            return "<1分钟"
        }
    }
}

struct CodexResetCreditsInfo: Codable, Sendable, Equatable {
    let availableCount: Int
    let earliestExpiry: Date?
    let totalEarnedCount: Int?

    var hasAvailableCard: Bool {
        availableCount > 0
    }

    var shortExpiryText: String? {
        guard let earliestExpiry else { return nil }
        return DateFormatters.monthDayTime.string(from: earliestExpiry)
    }
}

enum CodexRadarSignalMode: String, Codable, Sendable, Equatable {
    case confirmed  // Tibo global reset or card drop confirmed within spotlight window
    case announced  // Verified scheduled announcement with explicit target time
    case signal     // Recent positive candidate signal from @thsottiaux
    case history    // Historical interval quantile forecast (25% / 50%)
    case quiet      // Monitoring, insufficient interval samples
}

struct CodexGlobalResetRadarInfo: Codable, Sendable, Equatable {
    let mode: CodexRadarSignalMode
    let headline: String
    let summary: String?
    let primaryTargetDate: Date?
    let medianTargetDate: Date?
    let latestCompletedTitle: String?
    let latestCompletedAt: Date?
    let latestCandidateTitle: String?
    let latestCandidateAt: Date?
    let historicalResetCount: Int
    let fetchedAt: Date

    var isUrgentHighlight: Bool {
        mode == .confirmed || mode == .announced
    }

    var shortTargetDayText: String? {
        guard let target = primaryTargetDate else { return nil }
        return DateFormatters.monthDayOnly.string(from: target)
    }

    var shortTargetDateTimeText: String? {
        guard let target = primaryTargetDate else { return nil }
        return DateFormatters.monthDayTime.string(from: target)
    }

    func compactCountdownText(now: Date) -> String? {
        guard let target = primaryTargetDate else { return nil }
        let interval = target.timeIntervalSince(now)
        if interval <= 0 { return "窗口期" }
        let totalSeconds = Int(interval)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        let minutes = (totalSeconds % 3600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(max(1, minutes))m"
        }
    }

    func detailedCountdownText(now: Date) -> String? {
        guard let target = primaryTargetDate else { return nil }
        let interval = target.timeIntervalSince(now)
        if interval <= 0 { return "已进入预计窗口" }
        let totalSeconds = Int(interval)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        let minutes = (totalSeconds % 3600) / 60
        if days > 0 {
            return "\(days)天 \(hours)小时"
        } else if hours > 0 {
            return "\(hours)小时 \(minutes)分"
        } else {
            return "\(max(1, minutes))分钟"
        }
    }
}

struct CodexUsageSnapshot: Sendable, Equatable {
    let groups: [QuotaGroup]
    let planType: String?
    let creditsBalance: String?
    let ordinaryUsageAllowed: Bool?
    let subscriptionCycle: CodexSubscriptionCycle?
    let resetCredits: CodexResetCreditsInfo?
    let globalResetRadar: CodexGlobalResetRadarInfo?
    let isFromLocalSessionFallback: Bool

    var formattedPlanBadge: String? {
        guard let planType, !planType.isEmpty else { return nil }
        switch planType.lowercased() {
        case "free": return "Free"
        case "plus": return "Plus"
        case "pro": return "Pro"
        case "prolite": return "Pro Lite"
        case "team": return "Team"
        case "business": return "Business"
        case "enterprise": return "Enterprise"
        default: return planType.capitalized
        }
    }
}

// MARK: - Unified Quota Group & Bucket Models

struct QuotaGroup: Codable, Sendable, Identifiable, Equatable {
    let name: String
    let description: String?
    let buckets: [QuotaBucket]

    var id: String { name }

    var shortName: String {
        let lower = name.lowercased()
        if lower.contains("gemini") {
            return "Gemini"
        }
        if lower.contains("claude") || lower.contains("gpt") {
            return "Claude"
        }
        if lower == "codex" {
            return "Codex"
        }
        return name.replacingOccurrences(of: " Models", with: "")
            .replacingOccurrences(of: " models", with: "")
    }

    var shortCode: String {
        let lower = name.lowercased()
        if lower.contains("gemini") { return "G" }
        if lower.contains("claude") || lower.contains("gpt") { return "C" }
        if lower.contains("codex") { return "X" }
        return String(name.prefix(1)).uppercased()
    }

    var modelsSummary: String? {
        guard let desc = description, !desc.isEmpty else { return nil }
        let prefix = "Models within this group:"
        if let range = desc.range(of: prefix, options: .caseInsensitive) {
            return String(desc[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return desc
    }

    /// Always display shorter rolling windows (e.g. 5h) before longer windows (weekly / monthly).
    var orderedBuckets: [QuotaBucket] {
        buckets.sorted { lhs, rhs in
            lhs.sortPriority < rhs.sortPriority
        }
    }

    var lowestRemainingRatio: Double {
        buckets.map(\.remainingRatio).min() ?? 1.0
    }

    var mostConstrainedBucket: QuotaBucket? {
        buckets.min { $0.remainingRatio < $1.remainingRatio }
    }

    var primaryRingBucket: QuotaBucket? {
        orderedBuckets.first
    }

    var secondaryRingBucket: QuotaBucket? {
        orderedBuckets.count >= 2 ? orderedBuckets[1] : nil
    }

    var fiveHourBucket: QuotaBucket? {
        buckets.first { $0.window.lowercased() == "5h" }
    }

    var weeklyBucket: QuotaBucket? {
        buckets.first { $0.window.lowercased() == "weekly" }
    }
}

struct QuotaBucket: Codable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let description: String?
    let window: String
    let remainingFraction: Double?
    let resetTime: String?
    let remainingCount: Int?
    let limit: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case window
        case remainingFraction = "remaining_fraction"
        case resetTime = "reset_time"
        case remainingCount = "remaining_count"
        case limit
    }

    var sortPriority: Int {
        switch window.lowercased() {
        case "5h": return 0
        case "daily", "1d", "24h": return 1
        case "weekly", "7d": return 2
        case "monthly", "30d": return 3
        default: return 4
        }
    }

    var isShortWindow: Bool {
        let w = window.lowercased()
        return w == "5h" || w.hasSuffix("h") || w == "daily"
    }

    var windowTitle: String {
        switch window.lowercased() {
        case "5h": return "5 小时配额"
        case "weekly", "7d": return "每周配额"
        case "monthly", "30d": return "30 天配额"
        case "daily", "24h": return "每日配额"
        default: return name
        }
    }

    var compactWindowLabel: String {
        switch window.lowercased() {
        case "5h": return "5h"
        case "weekly", "7d": return "周"
        case "monthly", "30d": return "月"
        case "daily", "24h": return "日"
        default: return window
        }
    }

    var remainingRatio: Double {
        if let fraction = remainingFraction {
            return min(max(fraction, 0.0), 1.0)
        }
        if let rem = remainingCount, let lim = limit, lim > 0 {
            return min(max(Double(rem) / Double(lim), 0.0), 1.0)
        }
        return 0.0
    }

    var usedRatio: Double {
        1.0 - remainingRatio
    }

    var remainingPercent: Int {
        Int((remainingRatio * 100.0).rounded())
    }

    var usedPercent: Int {
        max(0, 100 - remainingPercent)
    }

    func displayedRatio(for mode: MetricDisplayMode) -> Double {
        switch mode {
        case .remaining: return remainingRatio
        case .used: return usedRatio
        }
    }

    func displayedPercent(for mode: MetricDisplayMode) -> Int {
        switch mode {
        case .remaining: return remainingPercent
        case .used: return usedPercent
        }
    }

    var healthLevel: QuotaHealth {
        if remainingRatio < 0.10 { return .critical }
        if remainingRatio < 0.20 { return .warning }
        return .healthy
    }

    var resetDate: Date? {
        guard let resetTime, !resetTime.isEmpty else { return nil }
        return DateFormatters.parseISO8601(resetTime)
    }

    func countdownText(now: Date) -> String {
        guard let target = resetDate else {
            return remainingRatio >= 0.999 ? "未消耗 · 满额" : "重置时间待定"
        }
        let interval = target.timeIntervalSince(now)
        if interval <= 0 {
            return "即将重置"
        }
        let totalSeconds = Int(interval)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        let minutes = (totalSeconds % 3600) / 60

        if days > 0 {
            return "\(days)天 \(hours)小时后重置"
        } else if hours > 0 {
            return "\(hours)小时 \(minutes)分后重置"
        } else if minutes > 0 {
            return "\(minutes)分钟后重置"
        } else {
            return "不足 1 分钟重置"
        }
    }

    func shortCountdownText(now: Date) -> String {
        guard let target = resetDate else {
            return remainingRatio >= 0.999 ? "满额" : "--"
        }
        let interval = target.timeIntervalSince(now)
        if interval <= 0 {
            return "重置中"
        }
        let totalSeconds = Int(interval)
        let days = totalSeconds / 86400
        let hours = (totalSeconds % 86400) / 3600
        let minutes = (totalSeconds % 3600) / 60

        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else if minutes > 0 {
            return "\(minutes)m"
        } else {
            return "<1m"
        }
    }

    func localResetClockText(now: Date) -> String? {
        guard let target = resetDate else { return nil }
        let cal = Calendar.current
        if cal.isDate(target, inSameDayAs: now) {
            return "今天 \(DateFormatters.timeOnly.string(from: target))"
        }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
           cal.isDate(target, inSameDayAs: tomorrow) {
            return "明天 \(DateFormatters.timeOnly.string(from: target))"
        }
        return DateFormatters.monthDayTime.string(from: target)
    }
}

enum QuotaHealth: Sendable {
    case healthy   // >= 20% remaining: Apple System Green
    case warning   // 10%..<20% remaining: Apple System Orange
    case critical  // < 10% remaining: Apple System Red

    var tintColor: Color {
        switch self {
        case .healthy: return Color(red: 0.188, green: 0.820, blue: 0.345)  // #30D158
        case .warning: return Color(red: 1.000, green: 0.624, blue: 0.039)  // #FF9F0A
        case .critical: return Color(red: 1.000, green: 0.271, blue: 0.227) // #FF453A
        }
    }
}

enum DateFormatters {
    private static let isoWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parseISO8601(_ string: String) -> Date? {
        isoWithFractional.date(from: string) ?? isoStandard.date(from: string)
    }

    static func formatISO8601(_ date: Date) -> String {
        isoStandard.string(from: date)
    }

    static let timeOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let monthDayOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM/dd"
        return f
    }()

    static let monthDayTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM/dd HH:mm"
        return f
    }()

    static let yearMonthDayTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()
}

// MARK: - User Preferences

enum WindowLevelMode: String, CaseIterable, Identifiable {
    case desktop
    case floating

    var id: String { rawValue }

    var label: String {
        switch self {
        case .desktop: return "贴合桌面"
        case .floating: return "置顶悬浮"
        }
    }
}

enum MetricDisplayMode: String, CaseIterable, Identifiable {
    case remaining
    case used

    var id: String { rawValue }

    var label: String {
        switch self {
        case .remaining: return "剩余配额"
        case .used: return "已用比例"
        }
    }

    var shortPrefix: String {
        switch self {
        case .remaining: return "剩"
        case .used: return "已用"
        }
    }
}

enum WidgetLayoutMode: String, CaseIterable, Identifiable {
    case expanded
    case compact

    var id: String { rawValue }

    var label: String {
        switch self {
        case .expanded: return "详细卡片"
        case .compact: return "精简条"
        }
    }
}

enum WidgetAppearanceMode: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark: return "深邃磨砂"
        case .light: return "纯白磨砂"
        case .system: return "液态通透"
        }
    }
}

enum MenuBarDisplayStyle: String, CaseIterable, Identifiable {
    case summary
    case lowest
    case iconOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .summary: return "双平台余量"
        case .lowest: return "最低余量"
        case .iconOnly: return "仅图标"
        }
    }
}

@MainActor
final class WidgetSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let platformFilter = "platformFilter"
        static let windowLevelMode = "windowLevelMode"
        static let metricMode = "metricMode"
        static let layoutMode = "layoutMode"
        static let appearanceMode = "appearanceMode"
        static let menuBarStyle = "menuBarStyle"
        static let refreshIntervalSeconds = "refreshIntervalSeconds"
        static let widgetOpacity = "widgetOpacity"
        static let showDesktopWidget = "showDesktopWidget"
        static let showMenuBarIcon = "showMenuBarIcon"
        static let showModelHints = "showModelHints"
        static let isPositionLocked = "isPositionLocked"
        static let widgetOriginX = "widgetOriginX"
        static let widgetOriginY = "widgetOriginY"
        static let hasSavedOrigin = "hasSavedOrigin"
    }

    @Published var platformFilter: PlatformFilterMode {
        didSet { defaults.set(platformFilter.rawValue, forKey: Keys.platformFilter) }
    }

    @Published var windowLevelMode: WindowLevelMode {
        didSet { defaults.set(windowLevelMode.rawValue, forKey: Keys.windowLevelMode) }
    }

    @Published var metricMode: MetricDisplayMode {
        didSet { defaults.set(metricMode.rawValue, forKey: Keys.metricMode) }
    }

    @Published var layoutMode: WidgetLayoutMode {
        didSet { defaults.set(layoutMode.rawValue, forKey: Keys.layoutMode) }
    }

    @Published var appearanceMode: WidgetAppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }

    @Published var menuBarStyle: MenuBarDisplayStyle {
        didSet { defaults.set(menuBarStyle.rawValue, forKey: Keys.menuBarStyle) }
    }

    @Published var refreshIntervalSeconds: Int {
        didSet { defaults.set(refreshIntervalSeconds, forKey: Keys.refreshIntervalSeconds) }
    }

    @Published var widgetOpacity: Double {
        didSet { defaults.set(widgetOpacity, forKey: Keys.widgetOpacity) }
    }

    @Published var showDesktopWidget: Bool {
        didSet {
            defaults.set(showDesktopWidget, forKey: Keys.showDesktopWidget)
            if !showDesktopWidget && !showMenuBarIcon {
                showMenuBarIcon = true
            }
        }
    }

    @Published var showMenuBarIcon: Bool {
        didSet {
            defaults.set(showMenuBarIcon, forKey: Keys.showMenuBarIcon)
            if !showMenuBarIcon && !showDesktopWidget {
                showDesktopWidget = true
            }
        }
    }

    @Published var showModelHints: Bool {
        didSet { defaults.set(showModelHints, forKey: Keys.showModelHints) }
    }

    @Published var isPositionLocked: Bool {
        didSet { defaults.set(isPositionLocked, forKey: Keys.isPositionLocked) }
    }

    init() {
        self.platformFilter = PlatformFilterMode(rawValue: defaults.string(forKey: Keys.platformFilter) ?? "") ?? .all
        self.windowLevelMode = WindowLevelMode(rawValue: defaults.string(forKey: Keys.windowLevelMode) ?? "") ?? .desktop
        self.metricMode = MetricDisplayMode(rawValue: defaults.string(forKey: Keys.metricMode) ?? "") ?? .remaining
        self.layoutMode = WidgetLayoutMode(rawValue: defaults.string(forKey: Keys.layoutMode) ?? "") ?? .expanded
        self.appearanceMode = WidgetAppearanceMode(rawValue: defaults.string(forKey: Keys.appearanceMode) ?? "") ?? .dark
        self.menuBarStyle = MenuBarDisplayStyle(rawValue: defaults.string(forKey: Keys.menuBarStyle) ?? "") ?? .summary

        let savedInterval = defaults.integer(forKey: Keys.refreshIntervalSeconds)
        self.refreshIntervalSeconds = savedInterval > 0 ? savedInterval : 60

        let savedOpacity = defaults.double(forKey: Keys.widgetOpacity)
        self.widgetOpacity = savedOpacity >= 0.5 ? savedOpacity : 0.94

        if defaults.object(forKey: Keys.showDesktopWidget) == nil {
            self.showDesktopWidget = true
        } else {
            self.showDesktopWidget = defaults.bool(forKey: Keys.showDesktopWidget)
        }

        if defaults.object(forKey: Keys.showMenuBarIcon) == nil {
            self.showMenuBarIcon = true
        } else {
            self.showMenuBarIcon = defaults.bool(forKey: Keys.showMenuBarIcon)
        }

        if defaults.object(forKey: Keys.showModelHints) == nil {
            self.showModelHints = true
        } else {
            self.showModelHints = defaults.bool(forKey: Keys.showModelHints)
        }

        self.isPositionLocked = defaults.bool(forKey: Keys.isPositionLocked)

        if !self.showDesktopWidget && !self.showMenuBarIcon {
            self.showDesktopWidget = true
            defaults.set(true, forKey: Keys.showDesktopWidget)
        }
    }

    var savedOrigin: NSPoint? {
        guard defaults.bool(forKey: Keys.hasSavedOrigin) else { return nil }
        return NSPoint(
            x: defaults.double(forKey: Keys.widgetOriginX),
            y: defaults.double(forKey: Keys.widgetOriginY)
        )
    }

    func saveOrigin(_ origin: NSPoint) {
        defaults.set(true, forKey: Keys.hasSavedOrigin)
        defaults.set(origin.x, forKey: Keys.widgetOriginX)
        defaults.set(origin.y, forKey: Keys.widgetOriginY)
    }
}
