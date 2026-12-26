import AppKit
import CryptoKit
import Foundation

// MARK: - Token Breakdown Data Models

struct TokenBreakdown: Codable, Sendable, Equatable {
    var inputTokens: Int64 = 0       // Non-cached fresh input tokens
    var cachedTokens: Int64 = 0      // Cache-read input tokens
    var outputTokens: Int64 = 0      // Output (+ reasoning) tokens
    var turns: Int = 0

    var totalTokens: Int64 {
        inputTokens + cachedTokens + outputTokens
    }

    mutating func add(_ other: TokenBreakdown) {
        inputTokens += other.inputTokens
        cachedTokens += other.cachedTokens
        outputTokens += other.outputTokens
        turns += other.turns
    }

    static func + (lhs: TokenBreakdown, rhs: TokenBreakdown) -> TokenBreakdown {
        TokenBreakdown(
            inputTokens: lhs.inputTokens + rhs.inputTokens,
            cachedTokens: lhs.cachedTokens + rhs.cachedTokens,
            outputTokens: lhs.outputTokens + rhs.outputTokens,
            turns: lhs.turns + rhs.turns
        )
    }

    /// Monotonic component-wise maximum for idempotent CRDT session merging.
    static func monotonicMax(_ lhs: TokenBreakdown, _ rhs: TokenBreakdown) -> TokenBreakdown {
        if rhs.totalTokens > lhs.totalTokens {
            return rhs
        } else if lhs.totalTokens > rhs.totalTokens {
            return lhs
        }
        return TokenBreakdown(
            inputTokens: max(lhs.inputTokens, rhs.inputTokens),
            cachedTokens: max(lhs.cachedTokens, rhs.cachedTokens),
            outputTokens: max(lhs.outputTokens, rhs.outputTokens),
            turns: max(lhs.turns, rhs.turns)
        )
    }
}

struct DeviceTokenShare: Codable, Sendable, Equatable, Identifiable {
    let deviceId: String
    let displayName: String
    let isCurrentDevice: Bool
    var totalTokens: Int64

    var id: String { deviceId }
}

struct DailyTokenRecord: Codable, Sendable, Equatable, Identifiable {
    let dateKey: String // Local "yyyy-MM-dd"
    var antigravity: TokenBreakdown = TokenBreakdown()
    var codex: TokenBreakdown = TokenBreakdown()
    var deviceShares: [DeviceTokenShare] = []

    var id: String { dateKey }

    var combined: TokenBreakdown {
        antigravity + codex
    }

    var totalTokens: Int64 {
        antigravity.totalTokens + codex.totalTokens
    }
}

// MARK: - Multi-Device Sync Status Model

struct SyncedDeviceSummary: Sendable, Equatable, Identifiable {
    let deviceId: String
    let displayName: String
    let isCurrentDevice: Bool
    let sessionCount: Int
    let totalTokens: Int64
    let lastUpdatedAt: Date

    var id: String { deviceId }
}

struct TokenSyncStatus: Sendable, Equatable {
    let localDeviceId: String
    let localDeviceName: String
    let isDriveConnected: Bool
    let driveSyncPath: String?
    let driveVolumeName: String?
    let lastDriveSyncAt: Date?
    let devices: [SyncedDeviceSummary]

    var deviceCount: Int {
        max(1, devices.count)
    }

    var hasMultipleDevices: Bool {
        devices.count > 1
    }

    var shortBadgeText: String {
        if let vol = driveVolumeName, isDriveConnected {
            return hasMultipleDevices ? "已同步 \(devices.count) 台 · \(vol)" : "已连接 \(vol)"
        }
        if hasMultipleDevices {
            return "已合并 \(devices.count) 台设备"
        }
        return "单机统计"
    }

    var detailedTooltip: String {
        var lines: [String] = ["— 多设备离线同步状态 —"]
        if isDriveConnected, let path = driveSyncPath {
            lines.append("移动硬盘状态：已连接（自动双向同步开启）")
            lines.append("同步账本目录：\(path)")
        } else {
            lines.append("移动硬盘状态：未插入（使用本机持久化缓存展示多机合并数据）")
        }
        if let syncAt = lastDriveSyncAt {
            lines.append("最近硬盘同步：\(DateFormatters.yearMonthDayTime.string(from: syncAt))")
        }
        lines.append("已收录设备（\(devices.count) 台，按会话 ID 自动去重）：")
        for dev in devices {
            let tag = dev.isCurrentDevice ? " [本机]" : ""
            lines.append("  • \(dev.displayName)\(tag)：累计 \(TokenFormatter.unified(dev.totalTokens))（\(dev.sessionCount) 个会话）")
        }
        return lines.joined(separator: "\n")
    }
}

enum TokenFormatter {
    private static let decimalFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = ","
        nf.usesGroupingSeparator = true
        return nf
    }()

    /// Exact comma-separated integer for hover tooltips (e.g. "376,906,808").
    static func detailed(_ count: Int64) -> String {
        decimalFormatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    /// Splits a token count into (numericString, chineseUnit) so digits can render in SF Mono
    /// while Chinese units render in crisp native SF Pro.
    static func chineseParts(_ count: Int64) -> (number: String, unit: String) {
        if count <= 0 { return ("0", "") }
        let d = Double(count)
        if d >= 100_000_000 {
            return (String(format: "%.2f", d / 100_000_000), "亿")
        } else if d >= 10_000 {
            let wan = d / 10_000
            if wan >= 100 {
                return (String(format: "%.0f", wan), "万")
            } else {
                return (String(format: "%.1f", wan), "万")
            }
        } else {
            return (detailed(count), "")
        }
    }

    /// Unified Chinese token unit string across the entire UI (e.g. "3.77亿", "7715万", "635万", "8,420").
    static func unified(_ count: Int64) -> String {
        let parts = chineseParts(count)
        return parts.number + parts.unit
    }

    static func compact(_ count: Int64) -> String {
        unified(count)
    }

    static func cellCompact(_ count: Int64) -> String {
        count > 0 ? unified(count) : ""
    }
}

// MARK: - Local File Mtime Parse Cache Schema (`Library/Caches`)

private struct CachedFileEntry: Codable, Sendable {
    let fileSize: UInt64
    let modifiedTime: TimeInterval
    let platform: String // "antigravity" or "codex"
    let daily: [String: TokenBreakdown]
}

private struct TokenDiskCache: Codable, Sendable {
    var version: Int = 1
    var files: [String: CachedFileEntry] = [:]
}

// MARK: - Durable Multi-Device CRDT Ledger Schema (`Library/Application Support` & Portable Drive `sync/devices/`)

private struct LedgerSessionRecord: Codable, Sendable {
    let platform: String // "antigravity" or "codex"
    var updatedAt: TimeInterval
    var daily: [String: TokenBreakdown] // "yyyy-MM-dd" -> TokenBreakdown

    var totalTokens: Int64 {
        daily.values.reduce(0) { $0 + $1.totalTokens }
    }
}

private struct DeviceTokenLedger: Codable, Sendable {
    var schemaVersion: Int = 1
    let deviceId: String
    var deviceName: String
    var updatedAt: TimeInterval
    var sessions: [String: LedgerSessionRecord] // Canonical sessionKey -> daily breakdown
}

private struct MultiDeviceLedgerStore: Codable, Sendable {
    var schemaVersion: Int = 1
    var lastDriveSyncTimestamp: TimeInterval? = nil
    var devices: [String: DeviceTokenLedger] = [:] // deviceId -> full historical ledger
}

private struct StoredDeviceIdentity: Codable, Sendable {
    let deviceId: String
    var customAlias: String?
}

private struct PortableSyncSummaryFile: Codable, Sendable {
    struct DeviceItem: Codable, Sendable {
        let deviceId: String
        let deviceName: String
        let sessionCount: Int
        let totalTokens: Int64
        let lastUpdatedISO: String
    }

    let schemaVersion: Int
    let lastSyncedISO: String
    let combinedTotalTokens: Int64
    let activeDayCount: Int
    let devices: [DeviceItem]
}

// MARK: - Token History & Multi-Device Offline Sync Service

@MainActor
final class TokenHistoryService: ObservableObject {
    @Published private(set) var dailyRecords: [String: DailyTokenRecord] = [:]
    @Published private(set) var syncStatus: TokenSyncStatus?
    @Published private(set) var isScanning: Bool = false
    @Published private(set) var lastScanned: Date?

    private var activeTask: Task<Void, Never>?
    private var isDriveSyncInFlight: Bool = false
    private var periodicTimer: Timer?
    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?

    init() {
        // Refresh daily token stats & sync portable drive every 90 seconds
        let timer = Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.periodicTimer = timer

        // Automatically run full multi-day bidirectional sync the moment a portable drive is plugged in!
        let wsCenter = NSWorkspace.shared.notificationCenter
        self.mountObserver = wsCenter.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                self?.refresh(force: true)
            }
        }

        self.unmountObserver = wsCenter.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.refresh(force: true)
            }
        }

        refresh()
    }

    deinit {
        periodicTimer?.invalidate()
        activeTask?.cancel()
        let wsCenter = NSWorkspace.shared.notificationCenter
        if let mountObserver { wsCenter.removeObserver(mountObserver) }
        if let unmountObserver { wsCenter.removeObserver(unmountObserver) }
    }

    func refresh(force: Bool = false) {
        if isScanning && !force { return }
        isScanning = true

        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            // Phase 1: Pure local scan + cached peer ledgers (instant, never blocks on external drive / TCC dialog)
            let (localRecords, localStatus) = await Task.detached(priority: .utility) {
                Self.scanLocalOnly()
            }.value

            guard !Task.isCancelled else { return }
            self.dailyRecords = localRecords
            self.syncStatus = localStatus
            self.lastScanned = Date()
            self.isScanning = false

            // Phase 2: Non-blocking portable drive bidirectional sync
            self.triggerPortableDriveSync()
        }
    }

    private func triggerPortableDriveSync() {
        guard !isDriveSyncInFlight else { return }
        isDriveSyncInFlight = true

        Task.detached(priority: .utility) { [weak self] in
            let syncedResult = Self.syncWithPortableDriveIfMounted()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isDriveSyncInFlight = false
                if let (mergedRecords, mergedStatus) = syncedResult {
                    self.dailyRecords = mergedRecords
                    self.syncStatus = mergedStatus
                }
            }
        }
    }

    /// CLI helper (`AntigravityUsage --sync-once`) for instant terminal/build-time ledger sync.
    nonisolated static func runCLISyncOnce() {
        _ = scanLocalOnly()
        if let (_, status) = syncWithPortableDriveIfMounted() {
            let path = status.driveSyncPath ?? "unknown"
            print("🔄 Synced \(status.devices.count) device(s) with portable drive: \(path)")
        } else {
            print("ℹ️ Local token ledger updated (no portable sync drive detected).")
        }
    }

    var todayKey: String {
        Self.localDayKey(from: Date())
    }

    var todayRecord: DailyTokenRecord {
        dailyRecords[todayKey] ?? DailyTokenRecord(dateKey: todayKey)
    }

    func record(for date: Date) -> DailyTokenRecord {
        let key = Self.localDayKey(from: date)
        return dailyRecords[key] ?? DailyTokenRecord(dateKey: key)
    }

    func monthlyTotals(year: Int, month: Int) -> (antigravity: TokenBreakdown, codex: TokenBreakdown, maxDayTotal: Int64, activeDays: Int) {
        let prefix = String(format: "%04d-%02d-", year, month)
        var agy = TokenBreakdown()
        var cdx = TokenBreakdown()
        var maxDay: Int64 = 0
        var active = 0

        for (key, rec) in dailyRecords where key.hasPrefix(prefix) {
            agy.add(rec.antigravity)
            cdx.add(rec.codex)
            let tot = rec.totalTokens
            if tot > 0 {
                active += 1
                if tot > maxDay { maxDay = tot }
            }
        }
        return (agy, cdx, maxDay, active)
    }

    nonisolated static func localDayKey(from date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    // MARK: - Storage Paths & Device Identity

    private nonisolated static var cacheFileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches")
        return caches
            .appendingPathComponent("com.antigravity.usagewidget", isDirectory: true)
            .appendingPathComponent("token_cache_v1.json")
    }

    private nonisolated static var appSupportDirURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("com.antigravity.usagewidget", isDirectory: true)
    }

    private nonisolated static var multiDeviceStoreURL: URL {
        appSupportDirURL.appendingPathComponent("multi_device_ledgers_v1.json")
    }

    private nonisolated static var deviceIdentityURL: URL {
        appSupportDirURL.appendingPathComponent("device_identity_v1.json")
    }

    private nonisolated static func resolveLocalDeviceIdentity() -> (id: String, name: String) {
        let rawHost = Host.current().localizedName
            ?? ProcessInfo.processInfo.hostName.replacingOccurrences(of: ".local", with: "")
        let cleanHost = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Mac" : rawHost

        if let data = try? Data(contentsOf: deviceIdentityURL),
           let stored = try? JSONDecoder().decode(StoredDeviceIdentity.self, from: data),
           !stored.deviceId.isEmpty {
            let alias = stored.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (alias?.isEmpty == false) ? alias! : cleanHost
            return (stored.deviceId, displayName)
        }

        // Seed deterministic hardware-derived ID once via IOPlatformUUID (hashed with SHA256 for privacy)
        let seedUUID = readHardwarePlatformUUID() ?? UUID().uuidString
        let digest = SHA256.hash(data: Data(seedUUID.utf8))
        let hexPrefix = digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        let deviceId = "mac-\(hexPrefix)"

        try? FileManager.default.createDirectory(at: appSupportDirURL, withIntermediateDirectories: true)
        let stored = StoredDeviceIdentity(deviceId: deviceId, customAlias: nil)
        if let encoded = try? JSONEncoder().encode(stored) {
            writeDataSafely(encoded, to: deviceIdentityURL)
        }
        return (deviceId, cleanHost)
    }

    private nonisolated static func readHardwarePlatformUUID() -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        proc.arguments = ["-rd1", "-c", "IOPlatformExpertDevice"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard let output = String(data: data, encoding: .utf8) else { return nil }
        for line in output.split(whereSeparator: \.isNewline) where line.contains("IOPlatformUUID") {
            let parts = line.split(separator: "\"")
            if let last = parts.last, last.count >= 16 {
                return String(last)
            }
        }
        return nil
    }

    /// Writes atomically on APFS and gracefully falls back to direct write on ExFAT external drives if atomic rename fails.
    private nonisolated static func writeDataSafely(_ data: Data, to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            try? data.write(to: url)
        }
    }

    private nonisolated static func loadCache() -> TokenDiskCache {
        guard let data = try? Data(contentsOf: cacheFileURL),
              let decoded = try? JSONDecoder().decode(TokenDiskCache.self, from: data),
              decoded.version == 1 else {
            return TokenDiskCache()
        }
        return decoded
    }

    private nonisolated static func saveCache(_ cache: TokenDiskCache) {
        if let data = try? JSONEncoder().encode(cache) {
            writeDataSafely(data, to: cacheFileURL)
        }
    }

    private nonisolated static func loadMultiDeviceStore() -> MultiDeviceLedgerStore {
        guard let data = try? Data(contentsOf: multiDeviceStoreURL),
              let decoded = try? JSONDecoder().decode(MultiDeviceLedgerStore.self, from: data),
              decoded.schemaVersion == 1 else {
            return MultiDeviceLedgerStore()
        }
        return decoded
    }

    private nonisolated static func saveMultiDeviceStore(_ store: MultiDeviceLedgerStore) {
        if let data = try? JSONEncoder().encode(store) {
            writeDataSafely(data, to: multiDeviceStoreURL)
        }
    }

    // MARK: - Portable Drive Sync Directory Auto-Discovery

    private nonisolated static func locatePortableSyncDirectory() -> (syncDir: URL, volumeName: String)? {
        let fm = FileManager.default

        // 1. Optional user-overridden sync directory via `defaults write com.antigravity.usagewidget customSyncDir "..."`
        if let customPath = UserDefaults.standard.string(forKey: "customSyncDir"),
           !customPath.isEmpty {
            let customURL = URL(fileURLWithPath: customPath, isDirectory: true)
            let parent = customURL.deletingLastPathComponent()
            if fm.fileExists(atPath: parent.path) {
                return (customURL, customURL.pathComponents.dropFirst(2).first ?? "自定义目录")
            }
        }

        // 2. Scan mounted external volumes under /Volumes/* for `Token statistics ` (with or without trailing space)
        let volumesRoot = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        guard let volumes = try? fm.contentsOfDirectory(
            at: volumesRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let folderNames = ["Token statistics ", "Token statistics"]
        for vol in volumes {
            // Skip root boot volume symlink (e.g. /Volumes/Macintosh HD -> /)
            if (try? vol.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                continue
            }
            for folder in folderNames {
                let projectDir = vol.appendingPathComponent(folder, isDirectory: true)
                let marker1 = projectDir.appendingPathComponent("AGENT_SETUP_GUIDE.md")
                let marker2 = projectDir.appendingPathComponent("scripts/build.sh")
                let marker3 = projectDir.appendingPathComponent("sync/devices")
                if fm.fileExists(atPath: marker1.path) ||
                   fm.fileExists(atPath: marker2.path) ||
                   fm.fileExists(atPath: marker3.path) {
                    let syncDir = projectDir.appendingPathComponent("sync", isDirectory: true)
                    return (syncDir, vol.lastPathComponent)
                }
            }
        }

        return nil
    }

    // MARK: - Canonical Session Key & CRDT Merge

    /// Produces a machine-independent unique key per conversation/rollout so identical sessions
    /// (e.g. moved to `archived_sessions` or copied between Macs) are NEVER double-counted.
    private nonisolated static func canonicalSessionKey(for path: String, platform: String) -> String {
        let url = URL(fileURLWithPath: path)
        if platform == "antigravity" {
            // Path pattern: ~/.gemini/antigravity/brain/<conversation-id>/.system_generated/logs/transcript.jsonl
            let comps = url.pathComponents
            if let brainIdx = comps.lastIndex(of: "brain"), brainIdx + 1 < comps.count {
                return "agy:\(comps[brainIdx + 1])"
            }
            return "agy:\(url.deletingLastPathComponent().lastPathComponent)"
        } else {
            // Codex rollout filename carries timestamp + UUID (e.g. rollout-2026-12-24T10-02-58-01a286e3-....jsonl)
            return "codex:\(url.deletingPathExtension().lastPathComponent)"
        }
    }

    /// Monotonically merges `incoming` ledger into `target` ledger without ever losing historical days or sessions.
    private nonisolated static func mergeDeviceLedger(
        target: inout DeviceTokenLedger,
        incoming: DeviceTokenLedger
    ) -> Bool {
        var changed = false
        if incoming.updatedAt > target.updatedAt && !incoming.deviceName.isEmpty {
            if target.deviceName != incoming.deviceName {
                target.deviceName = incoming.deviceName
                changed = true
            }
            target.updatedAt = incoming.updatedAt
        }

        for (sessionKey, inSession) in incoming.sessions {
            guard !inSession.daily.isEmpty else { continue }
            if var existing = target.sessions[sessionKey] {
                var sessionModified = false
                for (dayKey, inDay) in inSession.daily where inDay.totalTokens > 0 {
                    if let curDay = existing.daily[dayKey] {
                        let merged = TokenBreakdown.monotonicMax(curDay, inDay)
                        if merged != curDay {
                            existing.daily[dayKey] = merged
                            sessionModified = true
                        }
                    } else {
                        existing.daily[dayKey] = inDay
                        sessionModified = true
                    }
                }
                if sessionModified {
                    existing.updatedAt = max(existing.updatedAt, inSession.updatedAt)
                    target.sessions[sessionKey] = existing
                    changed = true
                }
            } else {
                target.sessions[sessionKey] = inSession
                changed = true
            }
        }
        return changed
    }

    // MARK: - Phase 1: Pure Local Incremental Scan (Zero External Volume I/O)

    private nonisolated static func scanLocalOnly() -> ([String: DailyTokenRecord], TokenSyncStatus) {
        let nowTs = Date().timeIntervalSince1970
        let localIdentity = resolveLocalDeviceIdentity()

        var cache = loadCache()
        var cacheDirty = false
        var seenPaths = Set<String>()
        let home = FileManager.default.homeDirectoryForCurrentUser

        let agyBrainRoot = home.appendingPathComponent(".gemini/antigravity/brain")
        let agyFiles = collectAntigravityTranscripts(under: agyBrainRoot)

        let codexRoots = [
            home.appendingPathComponent(".codex/sessions"),
            home.appendingPathComponent(".codex/archived_sessions")
        ]
        var codexFiles: [URL] = []
        for root in codexRoots {
            codexFiles.append(contentsOf: collectJSONLFiles(under: root))
        }

        for url in agyFiles {
            let path = url.path
            seenPaths.insert(path)
            guard let meta = fileMetadata(url) else { continue }

            if let cached = cache.files[path],
               cached.fileSize == meta.size,
               abs(cached.modifiedTime - meta.mtime) < 0.5,
               cached.platform == "antigravity" {
                continue
            }

            let daily = parseAntigravityTranscript(url: url)
            cache.files[path] = CachedFileEntry(
                fileSize: meta.size,
                modifiedTime: meta.mtime,
                platform: "antigravity",
                daily: daily
            )
            cacheDirty = true
        }

        for url in codexFiles {
            let path = url.path
            seenPaths.insert(path)
            guard let meta = fileMetadata(url) else { continue }

            if let cached = cache.files[path],
               cached.fileSize == meta.size,
               abs(cached.modifiedTime - meta.mtime) < 0.5,
               cached.platform == "codex" {
                continue
            }

            let daily = parseCodexSession(url: url)
            cache.files[path] = CachedFileEntry(
                fileSize: meta.size,
                modifiedTime: meta.mtime,
                platform: "codex",
                daily: daily
            )
            cacheDirty = true
        }

        for cachedPath in Array(cache.files.keys) where !seenPaths.contains(cachedPath) {
            cache.files.removeValue(forKey: cachedPath)
            cacheDirty = true
        }

        if cacheDirty {
            saveCache(cache)
        }

        // Fold local files into persistent Multi-Device Ledger Store (preserves deleted historical logs too!)
        var store = loadMultiDeviceStore()
        var storeDirty = false

        var localLedger = store.devices[localIdentity.id] ?? DeviceTokenLedger(
            deviceId: localIdentity.id,
            deviceName: localIdentity.name,
            updatedAt: nowTs,
            sessions: [:]
        )
        if localLedger.deviceName != localIdentity.name {
            localLedger.deviceName = localIdentity.name
            storeDirty = true
        }

        var freshLocalSessions: [String: LedgerSessionRecord] = [:]
        for (path, entry) in cache.files where !entry.daily.isEmpty {
            let sKey = canonicalSessionKey(for: path, platform: entry.platform)
            let nonZeroDaily = entry.daily.filter { $0.value.totalTokens > 0 }
            guard !nonZeroDaily.isEmpty else { continue }

            if var existing = freshLocalSessions[sKey] {
                for (day, bd) in nonZeroDaily {
                    if let prev = existing.daily[day] {
                        existing.daily[day] = TokenBreakdown.monotonicMax(prev, bd)
                    } else {
                        existing.daily[day] = bd
                    }
                }
                existing.updatedAt = max(existing.updatedAt, entry.modifiedTime)
                freshLocalSessions[sKey] = existing
            } else {
                freshLocalSessions[sKey] = LedgerSessionRecord(
                    platform: entry.platform,
                    updatedAt: entry.modifiedTime,
                    daily: nonZeroDaily
                )
            }
        }

        let incomingLocal = DeviceTokenLedger(
            deviceId: localIdentity.id,
            deviceName: localIdentity.name,
            updatedAt: nowTs,
            sessions: freshLocalSessions
        )
        if mergeDeviceLedger(target: &localLedger, incoming: incomingLocal) {
            localLedger.updatedAt = nowTs
            storeDirty = true
        }
        store.devices[localIdentity.id] = localLedger

        if storeDirty {
            saveMultiDeviceStore(store)
        }

        return aggregateStore(
            store: store,
            localIdentity: localIdentity,
            driveConnected: false,
            driveSyncPath: nil,
            driveVolumeName: nil
        )
    }

    // MARK: - Phase 2: Non-Blocking Portable Drive Bidirectional Sync

    private nonisolated static func syncWithPortableDriveIfMounted() -> ([String: DailyTokenRecord], TokenSyncStatus)? {
        guard let portable = locatePortableSyncDirectory() else {
            return nil
        }

        let nowTs = Date().timeIntervalSince1970
        let localIdentity = resolveLocalDeviceIdentity()
        var store = loadMultiDeviceStore()
        var storeDirty = false

        let devicesDir = portable.syncDir.appendingPathComponent("devices", isDirectory: true)
        try? FileManager.default.createDirectory(at: devicesDir, withIntermediateDirectories: true)

        // Import all device ledgers from portable drive into local store
        if let ledgerFiles = try? FileManager.default.contentsOfDirectory(
            at: devicesDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for fileURL in ledgerFiles where fileURL.pathExtension == "json" {
                guard let data = try? Data(contentsOf: fileURL),
                      let remoteLedger = try? JSONDecoder().decode(DeviceTokenLedger.self, from: data),
                      !remoteLedger.deviceId.isEmpty else {
                    continue
                }

                if var existingDev = store.devices[remoteLedger.deviceId] {
                    if mergeDeviceLedger(target: &existingDev, incoming: remoteLedger) {
                        store.devices[remoteLedger.deviceId] = existingDev
                        storeDirty = true
                    }
                } else {
                    store.devices[remoteLedger.deviceId] = remoteLedger
                    storeDirty = true
                }
            }
        }

        // Export local device ledger (and any locally cached peer ledgers missing on drive) back to portable drive
        let encoder = JSONEncoder()
        for (devId, devLedger) in store.devices {
            let targetURL = devicesDir.appendingPathComponent("\(devId).json")
            let isLocal = (devId == localIdentity.id)
            if isLocal || !FileManager.default.fileExists(atPath: targetURL.path) {
                if let data = try? encoder.encode(devLedger) {
                    writeDataSafely(data, to: targetURL)
                }
            }
        }

        store.lastDriveSyncTimestamp = nowTs
        storeDirty = true
        if storeDirty {
            saveMultiDeviceStore(store)
        }

        let (aggregated, status) = aggregateStore(
            store: store,
            localIdentity: localIdentity,
            driveConnected: true,
            driveSyncPath: portable.syncDir.path,
            driveVolumeName: portable.volumeName
        )

        // Write human- & Agent-readable SYNC_SUMMARY.json onto portable drive
        let summaryURL = portable.syncDir.appendingPathComponent("SYNC_SUMMARY.json")
        let combinedAllTime = status.devices.reduce(Int64(0)) { $0 + $1.totalTokens }
        let summaryPayload = PortableSyncSummaryFile(
            schemaVersion: 1,
            lastSyncedISO: DateFormatters.formatISO8601(Date()),
            combinedTotalTokens: combinedAllTime,
            activeDayCount: aggregated.values.filter { $0.totalTokens > 0 }.count,
            devices: status.devices.map {
                PortableSyncSummaryFile.DeviceItem(
                    deviceId: $0.deviceId,
                    deviceName: $0.displayName,
                    sessionCount: $0.sessionCount,
                    totalTokens: $0.totalTokens,
                    lastUpdatedISO: DateFormatters.formatISO8601($0.lastUpdatedAt)
                )
            }
        )
        let prettyEncoder = JSONEncoder()
        prettyEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? prettyEncoder.encode(summaryPayload) {
            writeDataSafely(data, to: summaryURL)
        }

        return (aggregated, status)
    }

    private nonisolated static func aggregateStore(
        store: MultiDeviceLedgerStore,
        localIdentity: (id: String, name: String),
        driveConnected: Bool,
        driveSyncPath: String?,
        driveVolumeName: String?
    ) -> ([String: DailyTokenRecord], TokenSyncStatus) {
        let displayNames = buildDisambiguatedDeviceNames(
            devices: store.devices,
            localDeviceId: localIdentity.id
        )

        struct WinningContribution {
            let deviceId: String
            let platform: String
            let breakdown: TokenBreakdown
        }

        var dedupedSessions: [String: [String: WinningContribution]] = [:]
        let orderedDevices = store.devices.values.sorted { lhs, rhs in
            if lhs.deviceId == localIdentity.id { return true }
            if rhs.deviceId == localIdentity.id { return false }
            return lhs.deviceId < rhs.deviceId
        }

        for dev in orderedDevices {
            for (sKey, sRec) in dev.sessions {
                var dayMap = dedupedSessions[sKey] ?? [:]
                for (dayKey, bd) in sRec.daily where bd.totalTokens > 0 {
                    if let prev = dayMap[dayKey] {
                        if bd.totalTokens > prev.breakdown.totalTokens {
                            dayMap[dayKey] = WinningContribution(
                                deviceId: dev.deviceId,
                                platform: sRec.platform,
                                breakdown: bd
                            )
                        }
                    } else {
                        dayMap[dayKey] = WinningContribution(
                            deviceId: dev.deviceId,
                            platform: sRec.platform,
                            breakdown: bd
                        )
                    }
                }
                dedupedSessions[sKey] = dayMap
            }
        }

        var aggregated: [String: DailyTokenRecord] = [:]
        var dayDeviceTotals: [String: [String: Int64]] = [:]
        var deviceGrandTotals: [String: Int64] = [:]

        for (_, dayMap) in dedupedSessions {
            for (dayKey, win) in dayMap {
                var rec = aggregated[dayKey] ?? DailyTokenRecord(dateKey: dayKey)
                if win.platform == "antigravity" {
                    rec.antigravity.add(win.breakdown)
                } else {
                    rec.codex.add(win.breakdown)
                }
                aggregated[dayKey] = rec

                let tok = win.breakdown.totalTokens
                dayDeviceTotals[dayKey, default: [:]][win.deviceId, default: 0] += tok
                deviceGrandTotals[win.deviceId, default: 0] += tok
            }
        }

        for (dayKey, devMap) in dayDeviceTotals {
            guard var rec = aggregated[dayKey] else { continue }
            rec.deviceShares = devMap.map { (devId, tot) in
                DeviceTokenShare(
                    deviceId: devId,
                    displayName: displayNames[devId] ?? devId,
                    isCurrentDevice: devId == localIdentity.id,
                    totalTokens: tot
                )
            }.sorted { lhs, rhs in
                if lhs.totalTokens != rhs.totalTokens { return lhs.totalTokens > rhs.totalTokens }
                return lhs.isCurrentDevice && !rhs.isCurrentDevice
            }
            aggregated[dayKey] = rec
        }

        let summaries: [SyncedDeviceSummary] = orderedDevices.map { dev in
            SyncedDeviceSummary(
                deviceId: dev.deviceId,
                displayName: displayNames[dev.deviceId] ?? dev.deviceName,
                isCurrentDevice: dev.deviceId == localIdentity.id,
                sessionCount: dev.sessions.count,
                totalTokens: deviceGrandTotals[dev.deviceId] ?? 0,
                lastUpdatedAt: Date(timeIntervalSince1970: dev.updatedAt)
            )
        }

        let status = TokenSyncStatus(
            localDeviceId: localIdentity.id,
            localDeviceName: displayNames[localIdentity.id] ?? localIdentity.name,
            isDriveConnected: driveConnected,
            driveSyncPath: driveSyncPath,
            driveVolumeName: driveVolumeName,
            lastDriveSyncAt: store.lastDriveSyncTimestamp.map { Date(timeIntervalSince1970: $0) },
            devices: summaries
        )

        return (aggregated, status)
    }

    private nonisolated static func buildDisambiguatedDeviceNames(
        devices: [String: DeviceTokenLedger],
        localDeviceId: String
    ) -> [String: String] {
        var nameCounts: [String: Int] = [:]
        for dev in devices.values {
            nameCounts[dev.deviceName, default: 0] += 1
        }
        var result: [String: String] = [:]
        for (id, dev) in devices {
            if (nameCounts[dev.deviceName] ?? 0) > 1 {
                let shortTag = String(id.suffix(4))
                result[id] = id == localDeviceId ? "\(dev.deviceName) (本机)" : "\(dev.deviceName) (#\(shortTag))"
            } else {
                result[id] = dev.deviceName
            }
        }
        return result
    }

    // MARK: - File Collectors & Streaming Parsers

    private nonisolated static func fileMetadata(_ url: URL) -> (size: UInt64, mtime: TimeInterval)? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize,
              let mod = values.contentModificationDate else {
            return nil
        }
        return (UInt64(max(0, size)), mod.timeIntervalSince1970)
    }

    private nonisolated static func collectAntigravityTranscripts(under brainRoot: URL) -> [URL] {
        guard let convDirs = try? FileManager.default.contentsOfDirectory(
            at: brainRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var urls: [URL] = []
        for dir in convDirs {
            let transcript = dir
                .appendingPathComponent(".system_generated/logs/transcript.jsonl")
            if FileManager.default.fileExists(atPath: transcript.path) {
                urls.append(transcript)
            }
        }
        return urls
    }

    private nonisolated static func collectJSONLFiles(under root: URL) -> [URL] {
        guard FileManager.default.fileExists(atPath: root.path),
              let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return []
        }
        var results: [URL] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            results.append(fileURL)
        }
        return results
    }

    private nonisolated static func streamLines(of url: URL, handler: (Data) -> Void) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }

        let chunkSize = 256 * 1024
        var carry = Data()
        let newline: UInt8 = 0x0A

        while true {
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
                let lineData = carry.subdata(in: searchStart..<nlIndex)
                if !lineData.isEmpty {
                    handler(lineData)
                }
                searchStart = carry.index(after: nlIndex)
            }
            if searchStart > carry.startIndex {
                carry.removeSubrange(carry.startIndex..<searchStart)
            }
        }

        if !carry.isEmpty {
            handler(carry)
        }
    }

    private nonisolated static func parseAntigravityTranscript(url: URL) -> [String: TokenBreakdown] {
        var daily: [String: TokenBreakdown] = [:]
        let needleOutput = Data("output_tokens".utf8)
        let needleInput = Data("input_tokens".utf8)

        streamLines(of: url) { lineData in
            guard lineData.range(of: needleOutput) != nil || lineData.range(of: needleInput) != nil else {
                return
            }
            guard let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else {
                return
            }

            let input = (obj["input_tokens"] as? NSNumber)?.int64Value ?? 0
            let cacheRead = (obj["cache_read_tokens"] as? NSNumber)?.int64Value ?? 0
            let cacheWrite = (obj["cache_write_tokens"] as? NSNumber)?.int64Value ?? 0
            let output = (obj["output_tokens"] as? NSNumber)?.int64Value ?? 0
            let thinking = (obj["thinking_tokens"] as? NSNumber)?.int64Value ?? 0

            let total = input + cacheRead + cacheWrite + output + thinking
            guard total > 0,
                  let createdAt = obj["created_at"] as? String,
                  let date = DateFormatters.parseISO8601(createdAt) else {
                return
            }

            let key = localDayKey(from: date)
            var entry = daily[key] ?? TokenBreakdown()
            entry.inputTokens += (input + cacheWrite)
            entry.cachedTokens += cacheRead
            entry.outputTokens += (output + thinking)
            entry.turns += 1
            daily[key] = entry
        }

        return daily
    }

    private nonisolated static func parseCodexSession(url: URL) -> [String: TokenBreakdown] {
        var daily: [String: TokenBreakdown] = [:]
        let needle = Data("\"token_count\"".utf8)
        var lastCumulativeTotal: Int64?

        streamLines(of: url) { lineData in
            guard lineData.range(of: needle) != nil else { return }
            guard let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any],
                  (payload["type"] as? String) == "token_count",
                  let info = payload["info"] as? [String: Any],
                  let totalUsage = info["total_token_usage"] as? [String: Any],
                  let cumTotal = (totalUsage["total_tokens"] as? NSNumber)?.int64Value else {
                return
            }

            if let prev = lastCumulativeTotal, prev == cumTotal {
                return
            }
            lastCumulativeTotal = cumTotal

            guard let lastUsage = info["last_token_usage"] as? [String: Any],
                  let ts = obj["timestamp"] as? String,
                  let date = DateFormatters.parseISO8601(ts) else {
                return
            }

            let rawInput = (lastUsage["input_tokens"] as? NSNumber)?.int64Value ?? 0
            let cached = (lastUsage["cached_input_tokens"] as? NSNumber)?.int64Value ?? 0
            let output = (lastUsage["output_tokens"] as? NSNumber)?.int64Value ?? 0
            let reportedTotal = (lastUsage["total_tokens"] as? NSNumber)?.int64Value ?? (rawInput + output)
            guard reportedTotal > 0 else { return }

            let freshInput = max(0, rawInput - cached)
            let key = localDayKey(from: date)
            var entry = daily[key] ?? TokenBreakdown()
            entry.inputTokens += freshInput
            entry.cachedTokens += min(cached, rawInput)
            entry.outputTokens += output
            entry.turns += 1
            daily[key] = entry
        }

        return daily
    }
}
