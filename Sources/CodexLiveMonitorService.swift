import Combine
import Foundation

// MARK: - Codex Real-Time Model & Downgrade ("降智") Snapshot

enum CodexAnomalySeverity: Int, Comparable, Sendable, Equatable {
    case none = 0
    case notice = 1
    case warning = 2
    case critical = 3

    static func < (lhs: CodexAnomalySeverity, rhs: CodexAnomalySeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct CodexAnomalyBadge: Sendable, Equatable, Identifiable {
    let id: String
    let label: String
    let detail: String
    let severity: CodexAnomalySeverity
}

struct CodexLiveExecutionSnapshot: Sendable, Equatable {
    // Baseline from ~/.codex/config.toml
    let configuredModel: String?
    let configuredEffort: String?

    // Active / latest session metadata
    let sessionId: String
    let projectName: String?
    let isSubagent: Bool
    let isActivelyRunning: Bool
    let lastActivityAt: Date

    // Model & reasoning effort telemetry
    let requestedModel: String?
    let actualResponseModel: String?
    let reasoningEffort: String?
    let serviceTier: String?
    let lastResponseId: String?

    // Turn & session intelligence metrics
    let turnOutputTokens: Int64
    let turnReasoningTokens: Int64
    let turnAPICalls: Int
    let compactionCount: Int

    // Explicit reroute / subagent alerts
    let explicitRerouteFrom: String?
    let explicitRerouteTo: String?
    let explicitRerouteReason: String?
    let safetyBufferingFasterModel: Bool
    let downgradedSubagentSummary: String?

    var effectiveModel: String {
        actualResponseModel ?? requestedModel ?? configuredModel ?? "未知模型"
    }

    var isServerVerified: Bool {
        actualResponseModel != nil
    }

    var formattedEffort: String? {
        guard let raw = reasoningEffort ?? configuredEffort, !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "xhigh": return "xHigh"
        case "high": return "High"
        case "medium": return "Med"
        case "low": return "Low"
        case "minimal": return "Min"
        case "none": return "Off"
        default: return raw.capitalized
        }
    }

    var reasoningRatio: Double? {
        guard turnOutputTokens > 0 else { return nil }
        return min(max(Double(turnReasoningTokens) / Double(turnOutputTokens), 0.0), 1.0)
    }

    var reasoningPercentInt: Int? {
        guard let ratio = reasoningRatio else { return nil }
        return Int((ratio * 100.0).rounded())
    }

    var anomalies: [CodexAnomalyBadge] {
        var list: [CodexAnomalyBadge] = []

        // 1. Explicit server-side model_reroute or safety_buffering faster-model fallback
        if let toModel = explicitRerouteTo, !toModel.isEmpty {
            let fromText = explicitRerouteFrom ?? requestedModel ?? "原模型"
            let reasonSuffix = explicitRerouteReason.map { "（原因：\($0)）" } ?? ""
            list.append(CodexAnomalyBadge(
                id: "reroute",
                label: "被重路由 → \(Self.shortModelName(toModel))",
                detail: "服务端下发 model_reroute：由 \(fromText) 切换至 \(toModel)\(reasonSuffix)",
                severity: .critical
            ))
        } else if safetyBufferingFasterModel {
            list.append(CodexAnomalyBadge(
                id: "safety_faster",
                label: "安全加速降级",
                detail: "服务端触发 safety_buffering faster-model，已临时切换至轻量加速模型",
                severity: .critical
            ))
        }

        // 2. Actual response.completed model != turn_context requested model
        if let req = requestedModel, let act = actualResponseModel,
           !req.isEmpty, !act.isEmpty,
           req.lowercased() != act.lowercased(),
           explicitRerouteTo == nil {
            list.append(CodexAnomalyBadge(
                id: "mismatch",
                label: "实测为 \(Self.shortModelName(act))",
                detail: "请求模型为 \(req)，但 OpenAI 响应报文实际返回模型为 \(act)",
                severity: .critical
            ))
        }

        // 3. Running a different / lower model than ~/.codex/config.toml default
        if let cfgModel = configuredModel, !cfgModel.isEmpty,
           let curModel = actualResponseModel ?? requestedModel, !curModel.isEmpty,
           cfgModel.lowercased() != curModel.lowercased(),
           list.isEmpty {
            list.append(CodexAnomalyBadge(
                id: "config_model_diff",
                label: "非默认模型",
                detail: "全局配置为 \(cfgModel)，当前会话运行在 \(curModel)",
                severity: .warning
            ))
        }

        // 4. Reasoning effort silently lower than configured baseline
        if let cfgEffort = configuredEffort, let curEffort = reasoningEffort {
            let cfgRank = Self.effortRank(cfgEffort)
            let curRank = Self.effortRank(curEffort)
            if cfgRank > 0 && curRank >= 0 && curRank < cfgRank {
                list.append(CodexAnomalyBadge(
                    id: "effort_drop",
                    label: "思考降为 \(formattedEffort ?? curEffort)",
                    detail: "全局配置思考档位为 \(cfgEffort)，当前会话实际为 \(curEffort)",
                    severity: .warning
                ))
            }
        }

        // 5. Subagent running on lower model / lower effort
        if let subWarn = downgradedSubagentSummary {
            list.append(CodexAnomalyBadge(
                id: "subagent_drop",
                label: "子代理被降档",
                detail: subWarn,
                severity: .warning
            ))
        }

        // 6. Very low reasoning token ratio under high/xhigh effort on non-trivial turns
        let effectiveEffortRank = Self.effortRank(reasoningEffort ?? configuredEffort ?? "")
        if effectiveEffortRank >= 3, turnOutputTokens >= 1500, let ratio = reasoningRatio {
            if turnReasoningTokens == 0 {
                list.append(CodexAnomalyBadge(
                    id: "zero_reasoning",
                    label: "本轮零思考",
                    detail: "当前为高思考档位，但本轮输出 \(turnOutputTokens) tokens 中思考 Token 为 0",
                    severity: .warning
                ))
            } else if ratio < 0.03 {
                let pctStr = String(format: "%.1f%%", ratio * 100.0)
                list.append(CodexAnomalyBadge(
                    id: "low_reasoning",
                    label: "思考极低 \(pctStr)",
                    detail: "高思考档位下本轮思考占比仅 \(pctStr)（\(turnReasoningTokens)/\(turnOutputTokens) tokens），可能出现直出敷衍",
                    severity: .warning
                ))
            }
        }

        // 7. Context auto-compaction ("失忆型降智")
        if compactionCount >= 3 {
            list.append(CodexAnomalyBadge(
                id: "compaction_heavy",
                label: "已压缩 ×\(compactionCount)",
                detail: "本会话已触发 \(compactionCount) 次上下文自动压缩（MidTurn Compact），早期细节易丢失导致体感降智，建议重开新会话",
                severity: .warning
            ))
        }

        return list.sorted { $0.severity > $1.severity }
    }

    var primaryAnomaly: CodexAnomalyBadge? {
        anomalies.first
    }

    var highestSeverity: CodexAnomalySeverity {
        primaryAnomaly?.severity ?? .none
    }

    static func effortRank(_ effort: String) -> Int {
        switch effort.lowercased() {
        case "none": return 0
        case "minimal": return 1
        case "low": return 2
        case "medium": return 3
        case "high": return 4
        case "xhigh": return 5
        default: return -1
        }
    }

    static func shortModelName(_ slug: String) -> String {
        if slug.count <= 18 { return slug }
        return slug.replacingOccurrences(of: "gpt-", with: "")
    }
}

// MARK: - Incremental Per-File Stream State

private struct TrackedSessionFileState: Sendable {
    let url: URL
    var readOffset: UInt64 = 0
    var modifiedTime: TimeInterval = 0

    var sessionId: String = ""
    var parentThreadId: String?
    var isSubagent: Bool = false
    var projectName: String?

    var requestedModel: String?
    var actualResponseModel: String?
    var reasoningEffort: String?
    var serviceTier: String?
    var lastResponseId: String?

    var activeTurnId: String?
    var isTurnInFlight: Bool = false
    var turnOutputTokens: Int64 = 0
    var turnReasoningTokens: Int64 = 0
    var turnAPICalls: Int = 0
    var compactionCount: Int = 0

    var explicitRerouteFrom: String?
    var explicitRerouteTo: String?
    var explicitRerouteReason: String?
    var safetyBufferingFasterModel: Bool = false
    var lastEventTimestamp: Date?
}

private final class MonitorCacheBox: @unchecked Sendable {
    private let lock = NSLock()
    var files: [String: TrackedSessionFileState] = [:]
    var cachedConfigMtime: TimeInterval = 0
    var configuredModel: String?
    var configuredEffort: String?

    func withLock<T>(_ body: (MonitorCacheBox) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(self)
    }
}

// MARK: - Live Monitor Observable Service

@MainActor
final class CodexLiveMonitorService: ObservableObject {
    @Published private(set) var snapshot: CodexLiveExecutionSnapshot?

    private var timer: Timer?
    private var isPolling: Bool = false
    private let cacheBox = MonitorCacheBox()

    init() {
        // Poll every 3 seconds; incremental byte-offset seek makes idle ticks <0.1ms
        let t = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        self.timer = t
        refreshNow()
    }

    deinit {
        timer?.invalidate()
    }

    func refreshNow() {
        guard !isPolling else { return }
        isPolling = true
        let box = self.cacheBox

        Task.detached(priority: .utility) { [weak self] in
            let latest = Self.pollLatestExecution(box: box)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.snapshot != latest {
                    self.snapshot = latest
                }
                self.isPolling = false
            }
        }
    }

    // MARK: - Off-Main-Thread Incremental Log Tailer

    private nonisolated static func pollLatestExecution(box: MonitorCacheBox) -> CodexLiveExecutionSnapshot? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let codexDir = home.appendingPathComponent(".codex", isDirectory: true)
        let sessionsRoot = codexDir.appendingPathComponent("sessions", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sessionsRoot.path) else { return nil }

        // 1. Read ~/.codex/config.toml if modified
        let configURL = codexDir.appendingPathComponent("config.toml")
        let configMeta = fileMeta(configURL)
        let (cfgModel, cfgEffort) = box.withLock { state -> (String?, String?) in
            if let meta = configMeta, abs(meta.mtime - state.cachedConfigMtime) > 0.5 {
                let parsed = parseCodexConfig(at: configURL)
                state.cachedConfigMtime = meta.mtime
                state.configuredModel = parsed.model
                state.configuredEffort = parsed.effort
            }
            return (state.configuredModel, state.configuredEffort)
        }

        // 2. Find recent rollout JSONL candidates (check recent day directories first for O(1) speed)
        let candidates = recentRolloutFiles(under: sessionsRoot, maxCount: 10)
        guard !candidates.isEmpty else { return nil }

        let candidatePaths = Set(candidates.map { $0.url.path })

        return box.withLock { state in
            // Prune cold files no longer in recent top 10 so memory stays tiny
            for key in Array(state.files.keys) where !candidatePaths.contains(key) {
                state.files.removeValue(forKey: key)
            }

            for item in candidates {
                let path = item.url.path
                var entry = state.files[path] ?? TrackedSessionFileState(
                    url: item.url,
                    sessionId: item.url.deletingPathExtension().lastPathComponent
                )
                if item.size < entry.readOffset {
                    // File truncated/recreated
                    entry = TrackedSessionFileState(
                        url: item.url,
                        sessionId: item.url.deletingPathExtension().lastPathComponent
                    )
                }
                if item.size > entry.readOffset {
                    advanceFileState(&entry, upToSize: item.size)
                }
                entry.modifiedTime = item.mtime
                state.files[path] = entry
            }

            // Prefer the newest active main user session; if a subagent was modified more recently,
            // still surface the active main session (or the subagent itself if standalone) and inspect subagents for downgrades.
            let sortedStates = candidates.compactMap { state.files[$0.url.path] }
            guard let newestAny = sortedStates.first else { return nil }

            let now = Date()
            let primary: TrackedSessionFileState = {
                // If newest file is a subagent and its parent session is also in recent files & active within 15 min,
                // check if the subagent itself is actively running right now.
                if newestAny.isSubagent,
                   let parentId = newestAny.parentThreadId,
                   let parent = sortedStates.first(where: { $0.sessionId == parentId && !$0.isSubagent }) {
                    let subAge = now.timeIntervalSince1970 - newestAny.modifiedTime
                    if subAge > 20 {
                        return parent
                    }
                }
                return newestAny
            }()

            // Check if any recent subagent (modified within last 15 minutes) used a downgraded model or effort
            var subagentDowngradeNote: String? = nil
            let baseModel = primary.actualResponseModel ?? primary.requestedModel ?? cfgModel
            let baseEffortRank = CodexLiveExecutionSnapshot.effortRank(primary.reasoningEffort ?? cfgEffort ?? "")

            for sub in sortedStates where sub.isSubagent && (now.timeIntervalSince1970 - sub.modifiedTime) < 900 {
                let subModel = sub.actualResponseModel ?? sub.requestedModel
                let subEffort = sub.reasoningEffort
                if let bm = baseModel, let sm = subModel, bm.lowercased() != sm.lowercased() {
                    subagentDowngradeNote = "活跃子代理使用了不同模型 \(sm)（主会话为 \(bm)）"
                    break
                }
                if let se = subEffort {
                    let sr = CodexLiveExecutionSnapshot.effortRank(se)
                    if baseEffortRank > 0 && sr >= 0 && sr < baseEffortRank {
                        subagentDowngradeNote = "活跃子代理思考档位被降为 \(se)"
                        break
                    }
                }
            }

            let secondsSinceWrite = now.timeIntervalSince1970 - primary.modifiedTime
            let isActivelyRunning = (primary.isTurnInFlight && secondsSinceWrite < 180) || secondsSinceWrite < 10

            let activityDate = primary.lastEventTimestamp ?? Date(timeIntervalSince1970: primary.modifiedTime)

            return CodexLiveExecutionSnapshot(
                configuredModel: cfgModel,
                configuredEffort: cfgEffort,
                sessionId: primary.sessionId,
                projectName: primary.projectName,
                isSubagent: primary.isSubagent,
                isActivelyRunning: isActivelyRunning,
                lastActivityAt: activityDate,
                requestedModel: primary.requestedModel,
                actualResponseModel: primary.actualResponseModel,
                reasoningEffort: primary.reasoningEffort,
                serviceTier: primary.serviceTier,
                lastResponseId: primary.lastResponseId,
                turnOutputTokens: primary.turnOutputTokens,
                turnReasoningTokens: primary.turnReasoningTokens,
                turnAPICalls: primary.turnAPICalls,
                compactionCount: primary.compactionCount,
                explicitRerouteFrom: primary.explicitRerouteFrom,
                explicitRerouteTo: primary.explicitRerouteTo,
                explicitRerouteReason: primary.explicitRerouteReason,
                safetyBufferingFasterModel: primary.safetyBufferingFasterModel,
                downgradedSubagentSummary: subagentDowngradeNote
            )
        }
    }

    private nonisolated static func fileMeta(_ url: URL) -> (size: UInt64, mtime: TimeInterval)? {
        guard let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
              vals.isRegularFile == true,
              let size = vals.fileSize,
              let mod = vals.contentModificationDate else {
            return nil
        }
        return (UInt64(max(0, size)), mod.timeIntervalSince1970)
    }

    /// Fast lookup of recent rollout `.jsonl` files by traversing newest year/month/day folders first.
    private nonisolated static func recentRolloutFiles(
        under sessionsRoot: URL,
        maxCount: Int
    ) -> [(url: URL, size: UInt64, mtime: TimeInterval)] {
        let fm = FileManager.default
        var collected: [(url: URL, size: UInt64, mtime: TimeInterval)] = []

        func sortedSubdirs(of dir: URL) -> [URL] {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return [] }
            return items
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
        }

        outer: for yearDir in sortedSubdirs(of: sessionsRoot) {
            for monthDir in sortedSubdirs(of: yearDir) {
                for dayDir in sortedSubdirs(of: monthDir) {
                    guard let files = try? fm.contentsOfDirectory(
                        at: dayDir,
                        includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
                        options: [.skipsHiddenFiles]
                    ) else { continue }

                    for f in files where f.pathExtension == "jsonl" {
                        if let meta = fileMeta(f) {
                            collected.append((f, meta.size, meta.mtime))
                        }
                    }
                    if collected.count >= maxCount * 2 {
                        break outer
                    }
                }
            }
        }

        collected.sort { $0.mtime > $1.mtime }
        return Array(collected.prefix(maxCount))
    }

    /// Minimal TOML top-level key reader for `model` and `model_reasoning_effort`.
    private nonisolated static func parseCodexConfig(at url: URL) -> (model: String?, effort: String?) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return (nil, nil)
        }
        var model: String?
        var effort: String?
        var insideSection = false

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[") {
                insideSection = true
                continue
            }
            guard !insideSection, let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            var val = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if let commentIdx = val.firstIndex(of: "#") {
                val = val[..<commentIdx].trimmingCharacters(in: .whitespaces)
            }
            val = val.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if key == "model", !val.isEmpty {
                model = val
            } else if key == "model_reasoning_effort", !val.isEmpty {
                effort = val
            }
        }
        return (model, effort)
    }

    // MARK: - High-Speed Byte-Needle Incremental JSONL Scanner

    private nonisolated static let needleSessionMeta = Data("\"session_meta\"".utf8)
    private nonisolated static let needleTurnContext = Data("\"turn_context\"".utf8)
    private nonisolated static let needleTokenUsageRecord = Data("\"token_usage_record\"".utf8)
    private nonisolated static let needleCompacted = Data("\"compacted\"".utf8)
    private nonisolated static let needleEventMsg = Data("\"event_msg\"".utf8)

    private nonisolated static let needleTaskStarted = Data("\"task_started\"".utf8)
    private nonisolated static let needleTaskComplete = Data("\"task_complete\"".utf8)
    private nonisolated static let needleTurnAborted = Data("\"turn_aborted\"".utf8)
    private nonisolated static let needleThreadSettings = Data("\"thread_settings_applied\"".utf8)
    private nonisolated static let needleModelReroute = Data("\"model_reroute\"".utf8)
    private nonisolated static let needleSafetyBuffering = Data("\"safety_buffering\"".utf8)
    private nonisolated static let needleModelVerification = Data("\"model_verification\"".utf8)

    private nonisolated static func advanceFileState(_ state: inout TrackedSessionFileState, upToSize: UInt64) {
        guard let handle = try? FileHandle(forReadingFrom: state.url) else { return }
        defer { try? handle.close() }

        do {
            try handle.seek(toOffset: state.readOffset)
        } catch {
            return
        }

        let chunkSize = 256 * 1024
        var carry = Data()
        let newline: UInt8 = 0x0A
        var consumedBytes: UInt64 = 0

        while state.readOffset + consumedBytes < upToSize {
            let chunk: Data
            do {
                guard let read = try handle.read(upToCount: chunkSize), !read.isEmpty else {
                    break
                }
                chunk = read
            } catch {
                break
            }

            carry.append(chunk)
            var searchStart = carry.startIndex
            while let nlIndex = carry[searchStart...].firstIndex(of: newline) {
                let lineLength = carry.distance(from: searchStart, to: nlIndex) + 1
                let lineData = carry.subdata(in: searchStart..<nlIndex)
                consumedBytes += UInt64(lineLength)
                if !lineData.isEmpty {
                    processLine(lineData, into: &state)
                }
                searchStart = carry.index(after: nlIndex)
            }
            if searchStart > carry.startIndex {
                carry.removeSubrange(carry.startIndex..<searchStart)
            }
        }

        // Only advance readOffset by complete newline-terminated lines so partial trailing writes
        // during an active stream are cleanly re-read on the next 3s tick.
        state.readOffset += consumedBytes
    }

    private nonisolated static func processLine(_ lineData: Data, into state: inout TrackedSessionFileState) {
        // Fast byte-level pre-filter: skips >98% of huge tool_call_output / world_state / message lines without JSON parsing
        let isTurnContext = lineData.range(of: needleTurnContext) != nil
        let isTokenRecord = !isTurnContext && lineData.range(of: needleTokenUsageRecord) != nil
        let isCompacted = !isTurnContext && !isTokenRecord && lineData.range(of: needleCompacted) != nil
        let isSessionMeta = state.readOffset == 0 && !isTurnContext && !isTokenRecord && lineData.range(of: needleSessionMeta) != nil

        var isRelevantEventMsg = false
        if !isTurnContext && !isTokenRecord && !isCompacted && !isSessionMeta && lineData.range(of: needleEventMsg) != nil {
            isRelevantEventMsg =
                lineData.range(of: needleTaskStarted) != nil ||
                lineData.range(of: needleTaskComplete) != nil ||
                lineData.range(of: needleTurnAborted) != nil ||
                lineData.range(of: needleThreadSettings) != nil ||
                lineData.range(of: needleModelReroute) != nil ||
                lineData.range(of: needleSafetyBuffering) != nil ||
                lineData.range(of: needleModelVerification) != nil
        }

        guard isTurnContext || isTokenRecord || isCompacted || isSessionMeta || isRelevantEventMsg else {
            return
        }

        guard let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
              let type = obj["type"] as? String else {
            return
        }

        if let tsStr = obj["timestamp"] as? String, let ts = DateFormatters.parseISO8601(tsStr) {
            state.lastEventTimestamp = ts
        }

        let payload = obj["payload"] as? [String: Any] ?? [:]

        switch type {
        case "session_meta":
            if let id = payload["id"] as? String, !id.isEmpty {
                state.sessionId = id
            }
            if let parent = payload["parent_thread_id"] as? String, !parent.isEmpty {
                state.parentThreadId = parent
                state.isSubagent = true
            } else if let threadSource = payload["thread_source"] as? String, threadSource == "subagent" {
                state.isSubagent = true
            }
            if let cwd = payload["cwd"] as? String, !cwd.isEmpty {
                state.projectName = URL(fileURLWithPath: cwd).lastPathComponent
            }

        case "turn_context":
            let turnId = payload["turn_id"] as? String
            if turnId != state.activeTurnId {
                state.activeTurnId = turnId
                state.turnOutputTokens = 0
                state.turnReasoningTokens = 0
                state.turnAPICalls = 0
                // Clear per-turn reroute flags when a new turn starts cleanly
                state.explicitRerouteFrom = nil
                state.explicitRerouteTo = nil
                state.explicitRerouteReason = nil
                state.safetyBufferingFasterModel = false
            }
            state.isTurnInFlight = true
            if let model = payload["model"] as? String, !model.isEmpty {
                state.requestedModel = model
            }
            if let effort = payload["effort"] as? String, !effort.isEmpty {
                state.reasoningEffort = effort
            }
            if let tier = payload["service_tier"] as? String, !tier.isEmpty {
                state.serviceTier = tier
            }
            if state.projectName == nil, let cwd = payload["cwd"] as? String, !cwd.isEmpty {
                state.projectName = URL(fileURLWithPath: cwd).lastPathComponent
            }

        case "token_usage_record":
            if let model = payload["model"] as? String, !model.isEmpty {
                state.actualResponseModel = model
            }
            if let respId = payload["response_id"] as? String, !respId.isEmpty {
                state.lastResponseId = respId
            }
            state.turnAPICalls += 1
            if let turnUsage = payload["turn_token_usage"] as? [String: Any] {
                if let out = (turnUsage["output_tokens"] as? NSNumber)?.int64Value {
                    state.turnOutputTokens = out
                }
                if let reas = (turnUsage["reasoning_output_tokens"] as? NSNumber)?.int64Value {
                    state.turnReasoningTokens = reas
                }
            } else if let usage = payload["usage"] as? [String: Any] {
                state.turnOutputTokens += (usage["output_tokens"] as? NSNumber)?.int64Value ?? 0
                state.turnReasoningTokens += (usage["reasoning_output_tokens"] as? NSNumber)?.int64Value ?? 0
            }

        case "compacted":
            state.compactionCount += 1

        case "event_msg":
            guard let eventType = payload["type"] as? String else { return }
            switch eventType {
            case "task_started":
                state.isTurnInFlight = true
            case "task_complete", "turn_aborted":
                state.isTurnInFlight = false
            case "thread_settings_applied":
                if let ts = payload["thread_settings"] as? [String: Any] {
                    if let m = ts["model"] as? String, !m.isEmpty {
                        state.requestedModel = m
                    }
                    if let e = ts["reasoning_effort"] as? String, !e.isEmpty {
                        state.reasoningEffort = e
                    }
                    if let tier = ts["service_tier"] as? String, !tier.isEmpty {
                        state.serviceTier = tier
                    }
                }
            case "model_reroute":
                state.explicitRerouteFrom = payload["from_model"] as? String
                state.explicitRerouteTo = (payload["to_model"] as? String) ?? (payload["model"] as? String)
                state.explicitRerouteReason = payload["reason"] as? String
            case "safety_buffering":
                if let faster = payload["faster_model"] as? Bool {
                    state.safetyBufferingFasterModel = faster
                } else {
                    state.safetyBufferingFasterModel = true
                }
            case "model_verification":
                if let serverModel = payload["server_model"] as? String, !serverModel.isEmpty {
                    state.actualResponseModel = serverModel
                }
            default:
                break
            }

        default:
            break
        }
    }
}
