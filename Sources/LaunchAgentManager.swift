import Foundation

@MainActor
final class LaunchAgentManager: ObservableObject {
    static let label = "com.antigravity.usagewidget"

    @Published private(set) var isEnabled: Bool = false

    private var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.label).plist")
    }

    init() {
        refreshStatus()
    }

    func refreshStatus() {
        isEnabled = FileManager.default.fileExists(atPath: plistURL.path)
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            install()
        } else {
            uninstall()
        }
        refreshStatus()
    }

    private func install() {
        let executablePath = Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments.first ?? ""
        guard !executablePath.isEmpty else { return }

        let launchAgentsDir = plistURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: launchAgentsDir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive",
            "EnvironmentVariables": [
                "PATH": "\(FileManager.default.homeDirectoryForCurrentUser.path)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            ]
        ]

        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
        } catch {
            NSLog("Failed to write LaunchAgent plist: \(error.localizedDescription)")
        }
    }

    private func uninstall() {
        try? FileManager.default.removeItem(at: plistURL)
    }
}
