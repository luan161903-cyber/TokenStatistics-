import AppKit
import Foundation

if CommandLine.arguments.contains("--sync-once") {
    TokenHistoryService.runCLISyncOnce()
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
