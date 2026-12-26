import AppKit
import SwiftUI

@MainActor
private final class CalendarViewState: ObservableObject {
    @Published var displayYear: Int
    @Published var displayMonth: Int
    @Published var selectedDateKey: String

    init() {
        let now = Date()
        let comps = Calendar.current.dateComponents([.year, .month], from: now)
        self.displayYear = comps.year ?? 2026
        self.displayMonth = comps.month ?? 12
        self.selectedDateKey = TokenHistoryService.localDayKey(from: now)
    }

    func stepMonth(_ delta: Int) {
        var comps = DateComponents()
        comps.year = displayYear
        comps.month = displayMonth
        comps.day = 1
        guard let current = Calendar.current.date(from: comps),
              let next = Calendar.current.date(byAdding: .month, value: delta, to: current) else {
            return
        }
        let nextComps = Calendar.current.dateComponents([.year, .month], from: next)
        displayYear = nextComps.year ?? displayYear
        displayMonth = nextComps.month ?? displayMonth
    }

    func jumpToToday() {
        let now = Date()
        let comps = Calendar.current.dateComponents([.year, .month], from: now)
        displayYear = comps.year ?? displayYear
        displayMonth = comps.month ?? displayMonth
        selectedDateKey = TokenHistoryService.localDayKey(from: now)
    }
}

private struct CalendarCellItem: Identifiable {
    let id: String
    let day: Int?
    let dateKey: String?
    let isToday: Bool
}

/// Renders numeric digits in SF Mono and Chinese unit suffixes ("万" / "亿") in crisp SF Pro.
struct MonoTokenText: View {
    let count: Int64
    let numberSize: CGFloat
    var unitSize: CGFloat? = nil
    var numberWeight: Font.Weight = .semibold
    var unitWeight: Font.Weight = .medium
    var numberColor: Color = .primary
    var unitColor: Color? = nil

    var body: some View {
        let parts = TokenFormatter.chineseParts(count)
        let resolvedUnitSize = unitSize ?? max(9, numberSize * 0.72)
        let resolvedUnitColor = unitColor ?? numberColor.opacity(0.75)

        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(parts.number)
                .font(.system(size: numberSize, weight: numberWeight, design: .monospaced))
                .foregroundStyle(numberColor)
            if !parts.unit.isEmpty {
                Text(parts.unit)
                    .font(.system(size: resolvedUnitSize, weight: unitWeight, design: .default))
                    .foregroundStyle(resolvedUnitColor)
            }
        }
    }
}

struct TokenCalendarRootView: View {
    @ObservedObject var tokenHistory: TokenHistoryService
    @ObservedObject var settings: WidgetSettings
    let onClose: () -> Void

    @StateObject private var state = CalendarViewState()

    private let weekdayHeaders = ["一", "二", "三", "四", "五", "六", "日"]

    private var isLight: Bool {
        settings.appearanceMode == .light
    }

    // Apple HIG semantic platform colors: System Blue (Antigravity) & System Green (Codex)
    private var agyColor: Color {
        AppleHIGPalette.systemBlue(isLight: isLight)
    }

    private var codexColor: Color {
        AppleHIGPalette.systemGreen(isLight: isLight)
    }

    private var heatBaseColor: Color {
        AppleHIGPalette.systemBlue(isLight: isLight)
    }

    private var hairlineColor: Color {
        isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.08)
    }

    private var monthSummary: (antigravity: TokenBreakdown, codex: TokenBreakdown, maxDayTotal: Int64, activeDays: Int) {
        tokenHistory.monthlyTotals(year: state.displayYear, month: state.displayMonth)
    }

    private var selectedRecord: DailyTokenRecord {
        tokenHistory.dailyRecords[state.selectedDateKey] ?? DailyTokenRecord(dateKey: state.selectedDateKey)
    }

    var body: some View {
        let summary = monthSummary
        let monthCombined = summary.antigravity.totalTokens + summary.codex.totalTokens

        VStack(alignment: .leading, spacing: 16) {
            // 1. Top Header & Month Switcher (quiet chrome)
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Button {
                        state.stepMonth(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(String(state.displayYear))
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        Text("年")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(String(state.displayMonth))
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .padding(.leading, 2)
                        Text("月")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        state.stepMonth(1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button("今天") {
                    state.jumpToToday()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary.opacity(0.78))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.primary.opacity(0.07), in: Capsule())

                Button {
                    tokenHistory.refresh(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(tokenHistory.isScanning ? 360 : 0))
                        .animation(
                            tokenHistory.isScanning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                            value: tokenHistory.isScanning
                        )
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("重新扫描本地 Token 日志并同步移动硬盘")

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("关闭日历（Esc）")
            }

            // 2. Editorial Hierarchical Monthly Overview (no 3-column KPI boxes!)
            monthlyOverviewSection(
                combined: monthCombined,
                agy: summary.antigravity.totalTokens,
                codex: summary.codex.totalTokens,
                activeDays: summary.activeDays
            )

            Rectangle()
                .fill(hairlineColor)
                .frame(height: 0.5)

            // 3. Frameless Calendar Heatmap Grid (no gray boxes on empty days)
            VStack(spacing: 7) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                    ForEach(weekdayHeaders, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.42))
                            .frame(maxWidth: .infinity)
                    }
                }

                let cells = buildMonthCells(year: state.displayYear, month: state.displayMonth)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 5) {
                    ForEach(cells) { cell in
                        if let day = cell.day, let key = cell.dateKey {
                            let rec = tokenHistory.dailyRecords[key]
                            dayCellView(
                                day: day,
                                dateKey: key,
                                isToday: cell.isToday,
                                isSelected: state.selectedDateKey == key,
                                record: rec,
                                monthMax: summary.maxDayTotal
                            )
                        } else {
                            Color.clear
                                .frame(height: 44)
                        }
                    }
                }
            }

            Rectangle()
                .fill(hairlineColor)
                .frame(height: 0.5)

            // 4. Selected Day Detail Section (frameless editorial typography)
            selectedDaySection(record: selectedRecord)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: 408)
        .background(
            UnifiedGlassSurface(
                appearanceMode: settings.appearanceMode,
                opacity: settings.widgetOpacity
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.14),
                    lineWidth: 0.75
                )
        )
        .preferredColorScheme(isLight ? .light : .dark)
    }

    // MARK: - Editorial Monthly Overview

    private func monthlyOverviewSection(combined: Int64, agy: Int64, codex: Int64, activeDays: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("本月 Token 总计")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.48))

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    MonoTokenText(
                        count: combined,
                        numberSize: 28,
                        unitSize: 15,
                        numberWeight: .semibold,
                        unitWeight: .medium,
                        numberColor: .primary,
                        unitColor: .primary.opacity(0.65)
                    )
                    .help("精确总计：\(TokenFormatter.detailed(combined)) tokens")

                    Text("\(activeDays) 天活跃")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.primary.opacity(0.46))

                    Spacer()

                    if let sync = tokenHistory.syncStatus,
                       (sync.isDriveConnected || sync.hasMultipleDevices) {
                        HStack(spacing: 4.5) {
                            Circle()
                                .fill(sync.isDriveConnected ? codexColor : Color.primary.opacity(0.38))
                                .frame(width: 5, height: 5)
                            Text(sync.shortBadgeText)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.62))
                        }
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .help(sync.detailedTooltip)
                    }
                }
            }

            // 5pt Apple Segmented Dual-Color Split Bar (3pt clean gap)
            GeometryReader { geo in
                let total = max(1, combined)
                let gap: CGFloat = (agy > 0 && codex > 0) ? 3 : 0
                let usable = max(0, geo.size.width - gap)
                let agyRatio = combined > 0 ? Double(agy) / Double(total) : 0
                let codexRatio = combined > 0 ? Double(codex) / Double(total) : 0

                if combined > 0 {
                    HStack(spacing: gap) {
                        if agy > 0 {
                            Capsule()
                                .fill(agyColor)
                                .frame(width: max(5, usable * CGFloat(agyRatio)))
                        }
                        if codex > 0 {
                            Capsule()
                                .fill(codexColor)
                                .frame(width: max(5, usable * CGFloat(codexRatio)))
                        }
                    }
                } else {
                    Capsule()
                        .fill(AppleHIGPalette.trackColor(isLight: isLight))
                }
            }
            .frame(height: 5)

            // Left / Right Split Legend Row
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 5) {
                    Circle().fill(agyColor).frame(width: 5.5, height: 5.5)
                    Text("Antigravity")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.58))
                    MonoTokenText(
                        count: agy,
                        numberSize: 11.5,
                        unitSize: 10,
                        numberWeight: .semibold,
                        numberColor: .primary.opacity(0.92)
                    )
                    Text("(\(shareText(part: agy, total: combined)))")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.46))
                }
                .help("Antigravity 精确值：\(TokenFormatter.detailed(agy)) tokens")

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    Circle().fill(codexColor).frame(width: 5.5, height: 5.5)
                    Text("Codex")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.58))
                    MonoTokenText(
                        count: codex,
                        numberSize: 11.5,
                        unitSize: 10,
                        numberWeight: .semibold,
                        numberColor: .primary.opacity(0.92)
                    )
                    Text("(\(shareText(part: codex, total: combined)))")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.46))
                }
                .help("Codex 精确值：\(TokenFormatter.detailed(codex)) tokens")
            }
        }
    }

    // MARK: - Day Cell (No box on empty days; single-hue 4-step heatmap + 2pt split micro-bar on active days)

    private func dayCellView(
        day: Int,
        dateKey: String,
        isToday: Bool,
        isSelected: Bool,
        record: DailyTokenRecord?,
        monthMax: Int64
    ) -> some View {
        let total = record?.totalTokens ?? 0
        let agyTotal = record?.antigravity.totalTokens ?? 0
        let codexTotal = record?.codex.totalTokens ?? 0

        return Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                state.selectedDateKey = dateKey
            }
        } label: {
            ZStack(alignment: .bottom) {
                VStack(spacing: 2.5) {
                    Text("\(day)")
                        .font(.system(size: 11.5, weight: isToday || isSelected ? .semibold : .medium, design: .monospaced))
                        .foregroundStyle(
                            isToday
                                ? agyColor
                                : (total > 0 ? Color.primary.opacity(0.95) : Color.primary.opacity(0.32))
                        )

                    if total > 0 {
                        MonoTokenText(
                            count: total,
                            numberSize: 8.5,
                            unitSize: 7.5,
                            numberWeight: .medium,
                            unitWeight: .regular,
                            numberColor: .primary.opacity(0.86),
                            unitColor: .primary.opacity(0.65)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    } else {
                        Text(" ")
                            .font(.system(size: 8.5))
                    }
                }
                .padding(.bottom, 5)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Crisp 2.5pt dual-platform micro-bar (System Blue vs System Green) with 2pt gap
                if total > 0 {
                    GeometryReader { geo in
                        let gap: CGFloat = (agyTotal > 0 && codexTotal > 0) ? 2 : 0
                        let w = max(0, geo.size.width - 14 - gap)
                        let agyW = w * CGFloat(Double(agyTotal) / Double(total))
                        let codexW = max(0, w - agyW)
                        HStack(spacing: gap) {
                            if agyTotal > 0 {
                                Capsule().fill(agyColor).frame(width: max(3, agyW))
                            }
                            if codexTotal > 0 {
                                Capsule().fill(codexColor).frame(width: max(3, codexW))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .frame(height: 2.5)
                    .padding(.bottom, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background {
                if total > 0 {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(singleHueHeatColor(total: total, maxTotal: monthMax))
                } else if isSelected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? Color.primary.opacity(0.78)
                            : (isToday ? agyColor.opacity(0.55) : Color.clear),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .help(dayCellTooltip(dateKey: dateKey, record: record))
    }

    // MARK: - Selected Day Section (Editorial, Frameless)

    private func selectedDaySection(record: DailyTokenRecord) -> some View {
        let total = record.totalTokens

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(formattedDayTitle(record.dateKey))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.78))

                Spacer()

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    MonoTokenText(
                        count: total,
                        numberSize: 19,
                        unitSize: 11.5,
                        numberWeight: .semibold,
                        unitWeight: .medium,
                        numberColor: .primary,
                        unitColor: .primary.opacity(0.65)
                    )
                    Text("tokens")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.primary.opacity(0.45))
                }
                .help("当日精确总计：\(TokenFormatter.detailed(total)) tokens")
            }

            if total > 0 {
                let agyTotal = record.antigravity.totalTokens
                let codexTotal = record.codex.totalTokens

                GeometryReader { geo in
                    let gap: CGFloat = (agyTotal > 0 && codexTotal > 0) ? 2.5 : 0
                    let usable = max(0, geo.size.width - gap)
                    let agyW = usable * CGFloat(Double(agyTotal) / Double(total))
                    let codexW = max(0, usable - agyW)

                    HStack(spacing: gap) {
                        if agyTotal > 0 {
                            Capsule().fill(agyColor).frame(width: max(5, agyW))
                        }
                        if codexTotal > 0 {
                            Capsule().fill(codexColor).frame(width: max(5, codexW))
                        }
                    }
                }
                .frame(height: 4)

                VStack(spacing: 8) {
                    platformDetailRow(
                        name: "Antigravity",
                        color: agyColor,
                        breakdown: record.antigravity,
                        dayTotal: total
                    )
                    platformDetailRow(
                        name: "Codex",
                        color: codexColor,
                        breakdown: record.codex,
                        dayTotal: total
                    )
                }

                if record.deviceShares.count > 1 {
                    HStack(spacing: 6) {
                        Text("设备分布")
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(.primary.opacity(0.42))

                        Text(
                            record.deviceShares.map { share in
                                "\(share.displayName) \(TokenFormatter.unified(share.totalTokens))"
                            }.joined(separator: "  ·  ")
                        )
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.62))
                        .lineLimit(1)

                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                }
            } else {
                Text("当日无 Token 消耗记录")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.primary.opacity(0.42))
                    .padding(.vertical, 2)
            }
        }
    }

    private func platformDetailRow(name: String, color: Color, breakdown: TokenBreakdown, dayTotal: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle().fill(color).frame(width: 5.5, height: 5.5)

                Text(name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(breakdown.totalTokens > 0 ? 0.90 : 0.45))

                if breakdown.turns > 0 {
                    Text("\(breakdown.turns) 次")
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(.primary.opacity(0.42))
                }

                Spacer()

                MonoTokenText(
                    count: breakdown.totalTokens,
                    numberSize: 12,
                    unitSize: 10,
                    numberWeight: .semibold,
                    numberColor: .primary.opacity(breakdown.totalTokens > 0 ? 0.92 : 0.40)
                )

                Text(shareText(part: breakdown.totalTokens, total: dayTotal))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.44))
                    .frame(width: 34, alignment: .trailing)
            }
            .help("\(name) 精确值：\(TokenFormatter.detailed(breakdown.totalTokens)) tokens")

            if breakdown.totalTokens > 0 {
                HStack(spacing: 8) {
                    metricSubPart(label: "输入", count: breakdown.inputTokens)
                    Text("·").foregroundStyle(.primary.opacity(0.24))
                    metricSubPart(label: "缓存", count: breakdown.cachedTokens)
                    Text("·").foregroundStyle(.primary.opacity(0.24))
                    metricSubPart(label: "输出", count: breakdown.outputTokens)
                }
                .font(.system(size: 10, weight: .regular))
                .padding(.leading, 11.5)
            }
        }
    }

    private func metricSubPart(label: String, count: Int64) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.primary.opacity(0.42))
            MonoTokenText(
                count: count,
                numberSize: 10,
                unitSize: 9,
                numberWeight: .medium,
                numberColor: .primary.opacity(0.68),
                unitColor: .primary.opacity(0.55)
            )
        }
        .help("\(label)精确值：\(TokenFormatter.detailed(count)) tokens")
    }

    // MARK: - Helpers

    /// Apple System Blue 4-step heatmap scale (clear magnitude contrast: 0.12 / 0.22 / 0.34 / 0.48).
    private func singleHueHeatColor(total: Int64, maxTotal: Int64) -> Color {
        guard total > 0, maxTotal > 0 else { return .clear }
        let ratio = min(1.0, max(0.0, Double(total) / Double(maxTotal)))
        let alpha: Double
        if ratio >= 0.75 {
            alpha = isLight ? 0.42 : 0.48
        } else if ratio >= 0.40 {
            alpha = isLight ? 0.29 : 0.34
        } else if ratio >= 0.15 {
            alpha = isLight ? 0.19 : 0.22
        } else {
            alpha = isLight ? 0.10 : 0.12
        }
        return heatBaseColor.opacity(alpha)
    }

    private func dayCellTooltip(dateKey: String, record: DailyTokenRecord?) -> String {
        guard let record, record.totalTokens > 0 else {
            return "\(dateKey)：0 tokens"
        }
        var lines = [
            "\(dateKey)：共 \(TokenFormatter.detailed(record.totalTokens)) tokens",
            "Antigravity：\(TokenFormatter.detailed(record.antigravity.totalTokens))",
            "Codex：\(TokenFormatter.detailed(record.codex.totalTokens))"
        ]
        if record.deviceShares.count > 1 {
            let devText = record.deviceShares
                .map { "\($0.displayName): \(TokenFormatter.unified($0.totalTokens))" }
                .joined(separator: " | ")
            lines.append("设备：\(devText)")
        }
        return lines.joined(separator: "\n")
    }

    private func shareText(part: Int64, total: Int64) -> String {
        guard total > 0, part > 0 else { return "0%" }
        let pct = Int((Double(part) / Double(total) * 100.0).rounded())
        return "\(pct)%"
    }

    private func formattedDayTitle(_ key: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "zh_CN")
        guard let date = df.date(from: key) else { return key }

        let out = DateFormatter()
        out.locale = Locale(identifier: "zh_CN")
        out.dateFormat = "M月d日 EEEE"
        let text = out.string(from: date)
        return key == tokenHistory.todayKey ? "\(text) · 今天" : text
    }

    private func buildMonthCells(year: Int, month: Int) -> [CalendarCellItem] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday first

        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1

        guard let firstOfMonth = cal.date(from: comps),
              let dayRange = cal.range(of: .day, in: .month, for: firstOfMonth) else {
            return []
        }

        let weekday = cal.component(.weekday, from: firstOfMonth)
        let leadingBlanks = (weekday + 5) % 7
        let todayKey = tokenHistory.todayKey

        var items: [CalendarCellItem] = []
        for idx in 0..<leadingBlanks {
            items.append(CalendarCellItem(id: "blank-\(idx)", day: nil, dateKey: nil, isToday: false))
        }

        for day in dayRange {
            let key = String(format: "%04d-%02d-%02d", year, month, day)
            items.append(CalendarCellItem(id: key, day: day, dateKey: key, isToday: key == todayKey))
        }
        return items
    }
}
