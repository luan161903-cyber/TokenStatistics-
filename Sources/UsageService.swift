import AppKit
import Combine
import Foundation

enum UsageFetchError: LocalizedError, Sendable {
    case binaryNotFound(String)
    case executionFailed(String)
    case invalidJSON(String)
    case apiError(String)
    case timedOut(String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound(let name):
            return "未找到 \(name) CLI"
        case .executionFailed(let message):
            return "执行失败：\(message)"
        case .invalidJSON(let detail):
            return "数据解析失败：\(detail)"
        case .apiError(let status):
            return "查询状态异常：\(status)"
        case .timedOut(let name):
            return "\(name) 请求超时，稍后自动重试"
        }
    }
}

@MainActor
final class UsageService: ObservableObject {
    // Antigravity state
    @Published private(set) var usageData: UsageData?
    @Published private(set) var antigravityError: String?

    // Codex state
    @Published private(set) var codexData: CodexUsageSnapshot?
    @Published private(set) var codexError: String?

    // Shared status
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var now: Date = Date()

    private var pollTimer: Timer?
    private var clockTimer: Timer?
    private var settingsCancellable: AnyCancellable?
    private var wakeObserver: NSObjectProtocol?
    private let settings: WidgetSettings
    private var activeFetchTask: Task<Void, Never>?
    private var fetchStartedAt: Date?

    init(settings: WidgetSettings) {
        self.settings = settings

        self.clockTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.now = Date()
            }
        }
        if let clockTimer {
            RunLoop.main.add(clockTimer, forMode: .common)
        }

        // Automatically recover & refresh shortly after Mac wakes from sleep
        self.wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                self?.refreshNow(force: true)
            }
        }

        self.settingsCancellable = settings.$refreshIntervalSeconds
            .removeDuplicates()
            .sink { [weak self] seconds in
                self?.restartPolling(interval: TimeInterval(seconds))
            }

        restartPolling(interval: TimeInterval(settings.refreshIntervalSeconds))
        refreshNow()
    }

    deinit {
        pollTimer?.invalidate()
        clockTimer?.invalidate()
        activeFetchTask?.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    func restartPolling(interval: TimeInterval) {
        pollTimer?.invalidate()
        let safeInterval = max(15, interval)
        pollTimer = Timer.scheduledTimer(withTimeInterval: safeInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
        if let pollTimer {
            RunLoop.main.add(pollTimer, forMode: .common)
        }
    }

    func refreshNow(force: Bool = false) {
        if isLoading && !force {
            // Watchdog: never stay stuck in loading state for more than 25 seconds
            if let started = fetchStartedAt, Date().timeIntervalSince(started) < 25 {
                return
            }
        }
        isLoading = true
        fetchStartedAt = Date()
        now = Date()

        let hasLiveCodexAlready = (codexData != nil && codexData?.isFromLocalSessionFallback == false)

        activeFetchTask?.cancel()
        activeFetchTask = Task { [weak self] in
            guard let self else { return }

            async let agyTask: Result<UsageData, UsageFetchError> = Task.detached(priority: .utility) {
                Self.fetchAntigravitySync()
            }.value

            async let codexTask: Result<CodexUsageSnapshot, UsageFetchError> = Task.detached(priority: .utility) {
                Self.fetchCodexSync(allowLocalFallback: !hasLiveCodexAlready, forceSubscriptionRefresh: force)
            }.value

            let (agyResult, codexResult) = await (agyTask, codexTask)
            guard !Task.isCancelled else { return }

            self.isLoading = false
            self.fetchStartedAt = nil
            self.now = Date()

            var anySuccess = false

            switch agyResult {
            case .success(let data):
                self.usageData = data
                self.antigravityError = nil
                anySuccess = true
            case .failure(let err):
                self.antigravityError = err.localizedDescription
            }

            switch codexResult {
            case .success(let snapshot):
                self.codexData = snapshot
                self.codexError = nil
                anySuccess = true
            case .failure(let err):
                self.codexError = err.localizedDescription
            }

            if anySuccess {
                self.lastUpdated = Date()
            }
        }
    }

    func visibleErrorMessage(for filter: PlatformFilterMode) -> String? {
        var messages: [String] = []
        if filter.includes(.antigravity), let err = antigravityError, usageData == nil {
            messages.append("Antigravity: \(err)")
        }
        if filter.includes(.codex), let err = codexError, codexData == nil {
            messages.append("Codex: \(err)")
        }
        return messages.isEmpty ? nil : messages.joined(separator: "；")
    }

    var hasAnyError: Bool {
        antigravityError != nil || codexError != nil
    }

    var lastUpdatedText: String {
        guard let lastUpdated else { return isLoading ? "正在同步..." : "尚未同步" }
        let elapsed = Int(now.timeIntervalSince(lastUpdated))
        if elapsed < 10 { return "刚刚更新" }
        if elapsed < 60 { return "\(elapsed) 秒前" }
        let mins = elapsed / 60
        if mins < 60 { return "\(mins) 分钟前" }
        return DateFormatters.timeOnly.string(from: lastUpdated)
    }

    // MARK: - Binary Lookup Helper

    nonisolated static func locateBinary(named name: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let full = "\(dir)/\(name)"
                if FileManager.default.isExecutableFile(atPath: full) {
                    return full
                }
            }
        }
        return nil
    }

    private nonisolated static func baseEnvironment() -> [String: String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        env["HOME"] = home
        env["NO_COLOR"] = "1"
        return env
    }

    // MARK: - 1. Antigravity (`agy usage --json`)

    private nonisolated static func fetchAntigravitySync() -> Result<UsageData, UsageFetchError> {
        guard let binaryPath = locateBinary(named: "agy") else {
            return .failure(.binaryNotFound("agy"))
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = ["usage", "--json"]
        process.environment = baseEnvironment()

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let finishSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finishSemaphore.signal() }

        do {
            try process.run()
        } catch {
            return .failure(.executionFailed(error.localizedDescription))
        }

        var stdoutData = Data()
        var stderrData = Data()
        let ioGroup = DispatchGroup()

        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }

        ioGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            ioGroup.leave()
        }

        if finishSemaphore.wait(timeout: .now() + 20) == .timedOut {
            if process.isRunning {
                process.terminate()
                kill(process.processIdentifier, SIGKILL)
            }
            return .failure(.timedOut("agy"))
        }
        _ = ioGroup.wait(timeout: .now() + 2)

        let rawStdout = String(data: stdoutData, encoding: .utf8) ?? ""
        let rawStderr = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard process.terminationStatus == 0 else {
            let errText = rawStderr.isEmpty ? "exit \(process.terminationStatus)" : rawStderr
            return .failure(.executionFailed(errText))
        }

        guard let jsonStart = rawStdout.firstIndex(of: "{"),
              let jsonEnd = rawStdout.lastIndex(of: "}") else {
            return .failure(.invalidJSON("未找到有效 JSON"))
        }
        let jsonSlice = String(rawStdout[jsonStart...jsonEnd])
        guard let jsonData = jsonSlice.data(using: .utf8) else {
            return .failure(.invalidJSON("UTF-8 编码错误"))
        }

        do {
            let envelope = try JSONDecoder().decode(AgyUsageEnvelope.self, from: jsonData)
            if let status = envelope.status, status.uppercased() != "SUCCESS" {
                return .failure(.apiError(status))
            }
            if let data = envelope.command?.data {
                return .success(data)
            }
            return .failure(.invalidJSON("缺少 command.data"))
        } catch {
            return .failure(.invalidJSON(error.localizedDescription))
        }
    }

    // MARK: - 2. Codex (`codex app-server` -> `account/rateLimits/read` + Subscription Cycle)

    private final class SubscriptionCacheBox: @unchecked Sendable {
        private let lock = NSLock()
        private var cached: CodexSubscriptionCycle?
        private var lastFetchedAt: Date?
        private var loadedDiskCache = false

        func getValidCached(maxAge: TimeInterval, now: Date) -> CodexSubscriptionCycle? {
            lock.lock()
            defer { lock.unlock() }
            if !loadedDiskCache {
                loadedDiskCache = true
                if let disk = Self.loadFromDisk(), disk.resetAt > now {
                    self.cached = disk
                }
            }
            guard let cycle = cached, cycle.resetAt > now else { return nil }
            if let last = lastFetchedAt, now.timeIntervalSince(last) < maxAge {
                return cycle
            }
            return nil
        }

        func getAnyUnexpired(now: Date) -> CodexSubscriptionCycle? {
            lock.lock()
            defer { lock.unlock() }
            if let cycle = cached, cycle.resetAt > now {
                return cycle
            }
            if let disk = Self.loadFromDisk(), disk.resetAt > now {
                self.cached = disk
                return disk
            }
            return nil
        }

        func store(_ cycle: CodexSubscriptionCycle, at now: Date) {
            lock.lock()
            self.cached = cycle
            self.lastFetchedAt = now
            self.loadedDiskCache = true
            lock.unlock()
            if !cycle.isEstimatedFromAnchor {
                Self.saveToDisk(cycle)
            }
        }

        private static var cacheURL: URL {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
            return caches
                .appendingPathComponent("com.antigravity.usagewidget", isDirectory: true)
                .appendingPathComponent("codex_subscription_v1.json")
        }

        private static func loadFromDisk() -> CodexSubscriptionCycle? {
            guard let data = try? Data(contentsOf: cacheURL) else { return nil }
            return try? JSONDecoder().decode(CodexSubscriptionCycle.self, from: data)
        }

        private static func saveToDisk(_ cycle: CodexSubscriptionCycle) {
            let dir = cacheURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(cycle) {
                try? data.write(to: cacheURL, options: .atomic)
            }
        }
    }

    private nonisolated static let subscriptionCache = SubscriptionCacheBox()
    private nonisolated static let resetCreditsCache = GenericTimedCacheBox<CodexResetCreditsInfo>(fileName: "codex_reset_credits_v1.json")
    private nonisolated static let resetRadarCache = GenericTimedCacheBox<CodexGlobalResetRadarInfo>(fileName: "codex_reset_radar_v1.json")

    private final class GenericTimedCacheBox<Value: Codable & Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private let fileName: String
        private var cached: Value?
        private var lastFetchedAt: Date?
        private var loadedDisk = false

        init(fileName: String) {
            self.fileName = fileName
        }

        func getFresh(maxAge: TimeInterval, now: Date) -> Value? {
            lock.lock()
            defer { lock.unlock() }
            loadDiskIfNeeded()
            guard let val = cached, let last = lastFetchedAt, now.timeIntervalSince(last) < maxAge else {
                return nil
            }
            return val
        }

        func getAnyCached() -> Value? {
            lock.lock()
            defer { lock.unlock() }
            loadDiskIfNeeded()
            return cached
        }

        func store(_ value: Value, at now: Date) {
            lock.lock()
            self.cached = value
            self.lastFetchedAt = now
            self.loadedDisk = true
            lock.unlock()
            saveToDisk(value)
        }

        private var cacheURL: URL {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
            return caches
                .appendingPathComponent("com.antigravity.usagewidget", isDirectory: true)
                .appendingPathComponent(fileName)
        }

        private func loadDiskIfNeeded() {
            guard !loadedDisk else { return }
            loadedDisk = true
            if let data = try? Data(contentsOf: cacheURL),
               let decoded = try? JSONDecoder().decode(Value.self, from: data) {
                self.cached = decoded
            }
        }

        private func saveToDisk(_ value: Value) {
            let dir = cacheURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(value) {
                try? data.write(to: cacheURL, options: .atomic)
            }
        }
    }

    private nonisolated static func fetchCodexSync(
        allowLocalFallback: Bool = true,
        forceSubscriptionRefresh: Bool = false
    ) -> Result<CodexUsageSnapshot, UsageFetchError> {
        guard let binaryPath = locateBinary(named: "codex") else {
            return .failure(.binaryNotFound("codex"))
        }

        if case .success(let liveSnapshot) = fetchCodexViaAppServer(
            binaryPath: binaryPath,
            forceSubscriptionRefresh: forceSubscriptionRefresh
        ) {
            return .success(liveSnapshot)
        }

        // Only fall back to local session log on initial cold start so stale cache never overwrites live data
        if allowLocalFallback, let localSnapshot = fetchCodexFromLatestSessionLog() {
            return .success(localSnapshot)
        }

        return .failure(.executionFailed("无法读取 Codex 配额，请确认 codex 已登录"))
    }

    private nonisolated static func fetchCodexViaAppServer(
        binaryPath: String,
        forceSubscriptionRefresh: Bool = false
    ) -> Result<CodexUsageSnapshot, UsageFetchError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = ["app-server"]
        process.environment = baseEnvironment()

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return .failure(.executionFailed(error.localizedDescription))
        }

        defer {
            try? stdinPipe.fileHandleForWriting.close()
            if process.isRunning {
                process.terminate()
            }
            // Brief wait so child never becomes a zombie
            DispatchQueue.global(qos: .background).async {
                process.waitUntilExit()
            }
        }

        let writeHandle = stdinPipe.fileHandleForWriting
        let readHandle = stdoutPipe.fileHandleForReading

        func sendJSON(_ payload: String) {
            if let data = (payload + "\n").data(using: .utf8) {
                try? writeHandle.write(contentsOf: data)
            }
        }

        // Send initialize immediately
        sendJSON(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"antigravity-usage-widget","version":"1.1.0"},"capabilities":{}}}"#)

        let doneSemaphore = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable {
            var result: Result<CodexUsageSnapshot, UsageFetchError> = .failure(.timedOut("codex"))
        }
        let box = Box()

        DispatchQueue.global(qos: .utility).async {
            var buffer = Data()
            var sentRead = false

            while true {
                let chunk = readHandle.availableData
                if chunk.isEmpty {
                    break
                }
                buffer.append(chunk)

                while let newlineRange = buffer.firstRange(of: Data([0x0A])) {
                    let lineData = buffer.subdata(in: buffer.startIndex..<newlineRange.lowerBound)
                    buffer.removeSubrange(buffer.startIndex...newlineRange.lowerBound)

                    guard !lineData.isEmpty,
                          let jsonObj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                        continue
                    }

                    if let idVal = jsonObj["id"] as? Int, idVal == 1, !sentRead {
                        sentRead = true
                        sendJSON(#"{"jsonrpc":"2.0","method":"initialized","params":{}}"#)
                        sendJSON(#"{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read","params":{}}"#)
                    } else if let idVal = jsonObj["id"] as? Int, idVal == 2 {
                        do {
                            let decoded = try JSONDecoder().decode(CodexRateLimitsRPCResponse.self, from: lineData)
                            if let res = decoded.result {
                                let subCycle = resolveCodexSubscriptionCycle(forceRefresh: forceSubscriptionRefresh)
                                let rpcCreditCount = res.rateLimitResetCredits?.availableCount
                                let resetCredits = resolveCodexResetCredits(
                                    rpcHintCount: rpcCreditCount,
                                    forceRefresh: forceSubscriptionRefresh
                                )
                                let radar = resolveCodexGlobalResetRadar(forceRefresh: forceSubscriptionRefresh)
                                if let snapshot = buildCodexSnapshot(
                                    from: res,
                                    subscriptionCycle: subCycle,
                                    resetCredits: resetCredits,
                                    globalResetRadar: radar,
                                    isLocalFallback: false
                                ) {
                                    box.result = .success(snapshot)
                                } else {
                                    box.result = .failure(.invalidJSON("Codex rateLimits 为空"))
                                }
                            } else {
                                box.result = .failure(.invalidJSON("Codex rateLimits 为空"))
                            }
                        } catch {
                            box.result = .failure(.invalidJSON(error.localizedDescription))
                        }
                        doneSemaphore.signal()
                        return
                    }
                }
            }
            doneSemaphore.signal()
        }

        if doneSemaphore.wait(timeout: .now() + 12) == .timedOut {
            return .failure(.timedOut("codex"))
        }
        return box.result
    }

    private nonisolated static func buildCodexSnapshot(
        from result: CodexRateLimitsResult,
        subscriptionCycle: CodexSubscriptionCycle?,
        resetCredits: CodexResetCreditsInfo?,
        globalResetRadar: CodexGlobalResetRadarInfo?,
        isLocalFallback: Bool
    ) -> CodexUsageSnapshot? {
        var pools: [CodexRateLimitPool] = []

        if let byId = result.rateLimitsByLimitId, !byId.isEmpty {
            let sortedKeys = byId.keys.sorted { lhs, rhs in
                if lhs == "codex" { return true }
                if rhs == "codex" { return false }
                return lhs < rhs
            }
            for key in sortedKeys {
                if let pool = byId[key] {
                    pools.append(pool)
                }
            }
        } else if let primaryPool = result.rateLimits {
            pools.append(primaryPool)
        }

        guard !pools.isEmpty else { return nil }

        let planType = pools.compactMap(\.planType).first
        let creditsBalance = pools.compactMap { pool -> String? in
            guard pool.credits?.hasCredits == true else { return nil }
            return pool.credits?.balance
        }.first

        var groups: [QuotaGroup] = []
        for (idx, pool) in pools.enumerated() {
            let poolId = pool.limitId ?? "codex-\(idx)"
            let groupName: String
            if let custom = pool.limitName, !custom.isEmpty {
                groupName = custom
            } else if poolId.lowercased() == "codex" {
                groupName = "Codex"
            } else {
                groupName = "Codex (\(poolId))"
            }

            var buckets: [QuotaBucket] = []
            if let primary = pool.primary {
                buckets.append(makeCodexBucket(id: "\(poolId)-primary", window: primary))
            }
            if let secondary = pool.secondary {
                buckets.append(makeCodexBucket(id: "\(poolId)-secondary", window: secondary))
            }

            if !buckets.isEmpty {
                let desc = planType.map { "OpenAI Codex · \($0.capitalized) 套餐" }
                groups.append(QuotaGroup(name: groupName, description: desc, buckets: buckets))
            }
        }

        guard !groups.isEmpty else { return nil }
        return CodexUsageSnapshot(
            groups: groups,
            planType: planType,
            creditsBalance: creditsBalance,
            ordinaryUsageAllowed: result.ordinaryUsageAllowed,
            subscriptionCycle: subscriptionCycle,
            resetCredits: resetCredits,
            globalResetRadar: globalResetRadar,
            isFromLocalSessionFallback: isLocalFallback
        )
    }

    // MARK: - Codex Banked Reset Credits & Global Tibo Reset Radar

    private nonisolated static func resolveCodexResetCredits(
        rpcHintCount: Int?,
        forceRefresh: Bool
    ) -> CodexResetCreditsInfo? {
        let now = Date()
        if !forceRefresh, let fresh = resetCreditsCache.getFresh(maxAge: 300, now: now) {
            // If RPC live count changed (e.g. a new reset card just arrived!), bypass cache immediately
            if rpcHintCount == nil || rpcHintCount == fresh.availableCount {
                return fresh
            }
        }

        let authURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")
        if let authData = try? Data(contentsOf: authURL),
           let authObj = try? JSONSerialization.jsonObject(with: authData) as? [String: Any],
           let tokens = authObj["tokens"] as? [String: Any],
           let accessToken = tokens["access_token"] as? String,
           let accountId = tokens["account_id"] as? String,
           !accessToken.isEmpty, !accountId.isEmpty,
           let live = fetchLiveResetCredits(accessToken: accessToken, accountId: accountId) {
            resetCreditsCache.store(live, at: now)
            return live
        }

        if let rpcHintCount {
            let fallback = CodexResetCreditsInfo(
                availableCount: max(0, rpcHintCount),
                earliestExpiry: resetCreditsCache.getAnyCached()?.earliestExpiry,
                totalEarnedCount: resetCreditsCache.getAnyCached()?.totalEarnedCount
            )
            resetCreditsCache.store(fallback, at: now)
            return fallback
        }

        return resetCreditsCache.getAnyCached()
    }

    private nonisolated static func fetchLiveResetCredits(
        accessToken: String,
        accountId: String
    ) -> CodexResetCreditsInfo? {
        guard let url = URL(string: "https://chatgpt.com/backend-api/wham/rate-limit-reset-credits") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 6.0
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(accountId, forHTTPHeaderField: "chatgpt-account-id")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("codex-cli/0.155.1", forHTTPHeaderField: "User-Agent")

        guard let bodyData = performSyncGET(request: request, timeout: 6.5),
              let obj = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] else {
            return nil
        }

        let available = (obj["available_count"] as? NSNumber)?.intValue ?? 0
        let totalEarned = (obj["total_earned_count"] as? NSNumber)?.intValue
        var expiries: [Date] = []

        if let creditsList = obj["credits"] as? [[String: Any]] {
            for item in creditsList {
                let status = (item["status"] as? String)?.lowercased()
                if let status, status != "available" && status != "active" {
                    continue
                }
                if let expStr = item["expires_at"] as? String,
                   let expDate = DateFormatters.parseISO8601(expStr),
                   expDate > Date() {
                    expiries.append(expDate)
                } else if let expTs = (item["expires_at"] as? NSNumber)?.doubleValue, expTs > 0 {
                    let expDate = Date(timeIntervalSince1970: expTs)
                    if expDate > Date() { expiries.append(expDate) }
                }
            }
        }

        return CodexResetCreditsInfo(
            availableCount: max(0, available),
            earliestExpiry: expiries.min(),
            totalEarnedCount: totalEarned
        )
    }

    private nonisolated static func resolveCodexGlobalResetRadar(forceRefresh: Bool) -> CodexGlobalResetRadarInfo? {
        let now = Date()
        if !forceRefresh, let fresh = resetRadarCache.getFresh(maxAge: 600, now: now) {
            return fresh
        }

        if let url = URL(string: "https://whenreset.uk/api/radar.json") {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 6.0
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("AntigravityUsageWidget/1.2", forHTTPHeaderField: "User-Agent")

            if let data = performSyncGET(request: req, timeout: 6.5),
               let parsed = parseWhenResetRadar(data: data, now: now) {
                resetRadarCache.store(parsed, at: now)
                return parsed
            }
        }

        return resetRadarCache.getAnyCached()
    }

    private nonisolated static func parseWhenResetRadar(
        data: Data,
        now: Date
    ) -> CodexGlobalResetRadarInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawEvents = root["events"] as? [[String: Any]] else {
            return nil
        }

        struct ParsedEvent {
            let id: String
            let occurrenceId: String
            let type: String
            let status: String
            let title: String
            let summary: String?
            let text: String
            let publishedAt: Date
            let resetAt: Date?
        }

        var events: [ParsedEvent] = []
        for item in rawEvents {
            guard let id = item["id"] as? String,
                  let type = item["type"] as? String,
                  let status = item["status"] as? String,
                  let title = item["title"] as? String,
                  let pubStr = item["publishedAt"] as? String,
                  let pubDate = DateFormatters.parseISO8601(pubStr) else {
                continue
            }
            let occ = (item["occurrenceId"] as? String) ?? id
            let summary = item["summary"] as? String
            let text = (item["text"] as? String) ?? ""
            let resetAt = (item["resetAt"] as? String).flatMap(DateFormatters.parseISO8601)
            events.append(ParsedEvent(
                id: id,
                occurrenceId: occ,
                type: type,
                status: status,
                title: title,
                summary: summary,
                text: text,
                publishedAt: pubDate,
                resetAt: resetAt
            ))
        }

        let completedActivities = events
            .filter { $0.status == "completed" && ($0.type == "reset" || $0.type == "card") && $0.publishedAt <= now }
            .sorted { $0.publishedAt < $1.publishedAt }

        // Deduplicate by occurrenceId (mirrors WhenReset `activityStatistics`)
        var uniqueByOcc: [String: ParsedEvent] = [:]
        for ev in completedActivities {
            uniqueByOcc[ev.occurrenceId] = ev
        }
        let orderedUnique = uniqueByOcc.values.sorted { $0.publishedAt < $1.publishedAt }
        let latestCompleted = orderedUnique.last

        // 1. Check 12-hour spotlight confirmed global reset / card drop (`hero.js`)
        let spotlightSeconds: TimeInterval = 12 * 3600
        let syncObj = root["sync"] as? [String: Any]
        let refObj = syncObj?["reference"] as? [String: Any]
        let heroObj = refObj?["hero"] as? [String: Any]
        let heroState = heroObj?["state"] as? String
        let spotlightUntil = (heroObj?["spotlightUntil"] as? String).flatMap(DateFormatters.parseISO8601)

        let recentCandidate = events
            .filter { $0.status != "dismissed" && $0.status != "completed" && $0.publishedAt <= now }
            .sorted { $0.publishedAt > $1.publishedAt }
            .first

        if heroState == "confirmed" && (spotlightUntil == nil || spotlightUntil! > now) {
            let hTitle = (heroObj?["title"] as? String) ?? "全局额度已重置"
            let hSummary = heroObj?["summary"] as? String
            return CodexGlobalResetRadarInfo(
                mode: .confirmed,
                headline: hTitle,
                summary: hSummary,
                primaryTargetDate: nil,
                medianTargetDate: nil,
                latestCompletedTitle: latestCompleted?.title,
                latestCompletedAt: latestCompleted?.publishedAt,
                latestCandidateTitle: recentCandidate?.title,
                latestCandidateAt: recentCandidate?.publishedAt,
                historicalResetCount: orderedUnique.count,
                fetchedAt: now
            )
        }

        if let last = latestCompleted,
           now.timeIntervalSince(last.publishedAt) < spotlightSeconds {
            let headline = last.type == "card" ? "官方刚发放重置卡" : "Tibo 宣布全局已重置"
            return CodexGlobalResetRadarInfo(
                mode: .confirmed,
                headline: headline,
                summary: last.summary,
                primaryTargetDate: nil,
                medianTargetDate: nil,
                latestCompletedTitle: last.title,
                latestCompletedAt: last.publishedAt,
                latestCandidateTitle: recentCandidate?.title,
                latestCandidateAt: recentCandidate?.publishedAt,
                historicalResetCount: orderedUnique.count,
                fetchedAt: now
            )
        }

        // 2. Check verified scheduled announcement (`status == "scheduled"` && `resetAt > now`)
        if let upcoming = events
            .filter({ $0.status == "scheduled" && ($0.resetAt ?? .distantPast) > now })
            .sorted(by: { ($0.resetAt ?? .distantFuture) < ($1.resetAt ?? .distantFuture) })
            .first {
            return CodexGlobalResetRadarInfo(
                mode: .announced,
                headline: upcoming.title,
                summary: upcoming.summary,
                primaryTargetDate: upcoming.resetAt,
                medianTargetDate: nil,
                latestCompletedTitle: latestCompleted?.title,
                latestCompletedAt: latestCompleted?.publishedAt,
                latestCandidateTitle: recentCandidate?.title,
                latestCandidateAt: recentCandidate?.publishedAt,
                historicalResetCount: orderedUnique.count,
                fetchedAt: now
            )
        }

        // 3. Compute historical quantile interval forecast (25% & 50% quantiles of intervals > current elapsed wait)
        var gapsDays: [Double] = []
        if orderedUnique.count >= 2 {
            for i in 1..<orderedUnique.count {
                let gap = orderedUnique[i].publishedAt.timeIntervalSince(orderedUnique[i - 1].publishedAt) / 86400.0
                if gap > 0 {
                    gapsDays.append(gap)
                }
            }
        }

        var q25Date: Date? = nil
        var q50Date: Date? = nil
        if let last = latestCompleted, gapsDays.count >= 5 {
            let elapsedDays = now.timeIntervalSince(last.publishedAt) / 86400.0
            let remainingGaps = gapsDays.filter { $0 > elapsedDays }.sorted()
            if !remainingGaps.isEmpty {
                let idx25 = Int(Double(remainingGaps.count - 1) * 0.25)
                let idx50 = Int(Double(remainingGaps.count - 1) * 0.50)
                q25Date = last.publishedAt.addingTimeInterval(remainingGaps[idx25] * 86400.0)
                q50Date = last.publishedAt.addingTimeInterval(remainingGaps[idx50] * 86400.0)
            }
        }

        // 4. Check fresh positive candidate signal within last 24 hours (published AFTER latest completed reset)
        let freshSignal = events
            .filter {
                $0.status != "dismissed" &&
                $0.status != "completed" &&
                $0.publishedAt <= now &&
                now.timeIntervalSince($0.publishedAt) < 24 * 3600 &&
                (latestCompleted == nil || $0.publishedAt > latestCompleted!.publishedAt)
            }
            .sorted { $0.publishedAt > $1.publishedAt }
            .first

        if let sig = freshSignal {
            return CodexGlobalResetRadarInfo(
                mode: .signal,
                headline: sig.title,
                summary: sig.summary,
                primaryTargetDate: q25Date,
                medianTargetDate: q50Date,
                latestCompletedTitle: latestCompleted?.title,
                latestCompletedAt: latestCompleted?.publishedAt,
                latestCandidateTitle: sig.title,
                latestCandidateAt: sig.publishedAt,
                historicalResetCount: orderedUnique.count,
                fetchedAt: now
            )
        }

        return CodexGlobalResetRadarInfo(
            mode: q25Date != nil ? .history : .quiet,
            headline: q25Date != nil ? "按历史间隔统计预测" : "等待新重置信号",
            summary: nil,
            primaryTargetDate: q25Date,
            medianTargetDate: q50Date,
            latestCompletedTitle: latestCompleted?.title,
            latestCompletedAt: latestCompleted?.publishedAt,
            latestCandidateTitle: recentCandidate?.title,
            latestCandidateAt: recentCandidate?.publishedAt,
            historicalResetCount: orderedUnique.count,
            fetchedAt: now
        )
    }

    private nonisolated static func performSyncGET(request: URLRequest, timeout: TimeInterval) -> Data? {
        final class DataBox: @unchecked Sendable {
            var data: Data?
            var status: Int = 0
        }
        let box = DataBox()
        let sema = DispatchSemaphore(value: 0)
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            box.data = data
            box.status = (response as? HTTPURLResponse)?.statusCode ?? 0
            sema.signal()
        }
        task.resume()
        if sema.wait(timeout: .now() + timeout) == .timedOut {
            task.cancel()
            return nil
        }
        guard box.status == 200 else { return nil }
        return box.data
    }

    // MARK: - Codex Subscription Cycle Resolver (Exact Billing API + Offline JWT Fallback)

    private nonisolated static func resolveCodexSubscriptionCycle(forceRefresh: Bool) -> CodexSubscriptionCycle? {
        let now = Date()
        if !forceRefresh, let fresh = subscriptionCache.getValidCached(maxAge: 900, now: now) {
            return fresh
        }

        let authURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")
        guard let authData = try? Data(contentsOf: authURL),
              let authObj = try? JSONSerialization.jsonObject(with: authData) as? [String: Any],
              let tokens = authObj["tokens"] as? [String: Any] else {
            return subscriptionCache.getAnyUnexpired(now: now)
        }

        if let accessToken = tokens["access_token"] as? String,
           let accountId = tokens["account_id"] as? String,
           !accessToken.isEmpty, !accountId.isEmpty,
           let liveCycle = fetchLiveSubscriptionCycle(accessToken: accessToken, accountId: accountId) {
            subscriptionCache.store(liveCycle, at: now)
            return liveCycle
        }

        if let cached = subscriptionCache.getAnyUnexpired(now: now) {
            return cached
        }

        if let idToken = tokens["id_token"] as? String,
           let estimated = estimateSubscriptionCycleFromJWT(idToken, now: now) {
            subscriptionCache.store(estimated, at: now)
            return estimated
        }

        return nil
    }

    private nonisolated static func fetchLiveSubscriptionCycle(
        accessToken: String,
        accountId: String
    ) -> CodexSubscriptionCycle? {
        var comps = URLComponents(string: "https://chatgpt.com/backend-api/subscriptions")
        comps?.queryItems = [URLQueryItem(name: "account_id", value: accountId)]
        guard let url = comps?.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 6.0
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(accountId, forHTTPHeaderField: "chatgpt-account-id")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("codex-cli/0.155.1", forHTTPHeaderField: "User-Agent")

        final class ResponseBox: @unchecked Sendable {
            var data: Data?
            var statusCode: Int = 0
        }
        let box = ResponseBox()
        let sema = DispatchSemaphore(value: 0)

        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            box.data = data
            box.statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            sema.signal()
        }
        task.resume()

        if sema.wait(timeout: .now() + 6.5) == .timedOut {
            task.cancel()
            return nil
        }

        guard box.statusCode == 200,
              let bodyData = box.data,
              let obj = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any] else {
            return nil
        }

        let entitlement = obj["entitlement"] as? [String: Any]
        let lastSub = obj["last_active_subscription"] as? [String: Any]

        // Prefer exact billing cycle boundary (`renews_at` or `active_until`) over Stripe's +6h grace `expires_at`
        let resetCandidates: [String?] = [
            entitlement?["renews_at"] as? String,
            obj["active_until"] as? String,
            entitlement?["cancels_at"] as? String,
            entitlement?["expires_at"] as? String
        ]
        guard let resetAt = resetCandidates.compactMap({ $0 }).compactMap(DateFormatters.parseISO8601).first else {
            return nil
        }

        let startDate = (obj["active_start"] as? String).flatMap(DateFormatters.parseISO8601)
        let billingPeriod = (obj["billing_period"] as? String) ?? (entitlement?["billing_period"] as? String)
        let willRenew = (obj["will_renew"] as? Bool) ?? (lastSub?["will_renew"] as? Bool)

        return CodexSubscriptionCycle(
            activeStart: startDate,
            resetAt: resetAt,
            billingPeriod: billingPeriod,
            willRenew: willRenew,
            isEstimatedFromAnchor: false
        )
    }

    private nonisolated static func estimateSubscriptionCycleFromJWT(_ jwt: String, now: Date) -> CodexSubscriptionCycle? {
        let parts = jwt.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 {
            b64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let payloadData = Data(base64Encoded: b64),
              let claims = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
              let authClaims = claims["https://api.openai.com/auth"] as? [String: Any],
              let anchorStr = authClaims["chatgpt_subscription_active_start"] as? String,
              let anchorDate = DateFormatters.parseISO8601(anchorStr) else {
            return nil
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var monthsToAdd = 1
        var candidate = anchorDate
        while candidate <= now && monthsToAdd <= 120 {
            if let next = cal.date(byAdding: .month, value: monthsToAdd, to: anchorDate) {
                candidate = next
            }
            monthsToAdd += 1
        }
        guard candidate > now else { return nil }
        let prevStart = cal.date(byAdding: .month, value: -1, to: candidate)

        return CodexSubscriptionCycle(
            activeStart: prevStart,
            resetAt: candidate,
            billingPeriod: "monthly",
            willRenew: nil,
            isEstimatedFromAnchor: true
        )
    }

    private nonisolated static func makeCodexBucket(id: String, window: CodexRateLimitWindow) -> QuotaBucket {
        let usedPct = min(max(window.usedPercent ?? 0.0, 0.0), 100.0)
        let remainingFraction = max(0.0, min(1.0, 1.0 - usedPct / 100.0))
        let mins = window.durationMinutes

        let windowTag: String
        let title: String
        switch mins {
        case 240...360:
            windowTag = "5h"
            title = "5 小时配额"
        case 1400...1500:
            windowTag = "daily"
            title = "每日配额"
        case 9500...10500:
            windowTag = "weekly"
            title = "每周配额"
        case 40000...45000:
            windowTag = "monthly"
            title = "30 天配额"
        default:
            if mins < 1440 {
                let h = max(1, mins / 60)
                windowTag = "\(h)h"
                title = "\(h) 小时配额"
            } else {
                let d = max(1, mins / 1440)
                windowTag = "\(d)d"
                title = "\(d) 天配额"
            }
        }

        let resetISO: String?
        if let ts = window.resetsAt, ts > 0 {
            resetISO = DateFormatters.formatISO8601(Date(timeIntervalSince1970: ts))
        } else {
            resetISO = nil
        }

        return QuotaBucket(
            id: id,
            name: title,
            description: nil,
            window: windowTag,
            remainingFraction: remainingFraction,
            resetTime: resetISO,
            remainingCount: nil,
            limit: nil
        )
    }

    /// Fallback: scans the newest Codex local session JSONL for the last `token_count` -> `rate_limits`.
    private nonisolated static func fetchCodexFromLatestSessionLog() -> CodexUsageSnapshot? {
        let sessionsRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions")
        guard let enumerator = FileManager.default.enumerator(
            at: sessionsRoot,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var newestFile: (url: URL, date: Date)?
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            if let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]),
               let modDate = values.contentModificationDate {
                if newestFile == nil || modDate > newestFile!.date {
                    newestFile = (fileURL, modDate)
                }
            }
        }

        guard let targetURL = newestFile?.url,
              let content = try? String(contentsOf: targetURL, encoding: .utf8) else {
            return nil
        }

        for line in content.split(separator: "\n").reversed() where line.contains("rate_limits") {
            guard let lineData = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  let rateLimitsObj = payload["rate_limits"],
                  let rlData = try? JSONSerialization.data(withJSONObject: rateLimitsObj),
                  let pool = try? JSONDecoder().decode(CodexRateLimitPool.self, from: rlData) else {
                continue
            }

            let wrapped = CodexRateLimitsResult(
                ordinaryUsageAllowed: nil,
                rateLimits: pool,
                rateLimitsByLimitId: nil,
                rateLimitResetCredits: nil
            )
            let cachedSub = subscriptionCache.getAnyUnexpired(now: Date())
            let cachedCredits = resetCreditsCache.getAnyCached()
            let cachedRadar = resetRadarCache.getAnyCached()
            if let snap = buildCodexSnapshot(
                from: wrapped,
                subscriptionCycle: cachedSub,
                resetCredits: cachedCredits,
                globalResetRadar: cachedRadar,
                isLocalFallback: true
            ) {
                return snap
            }
        }

        return nil
    }
}
