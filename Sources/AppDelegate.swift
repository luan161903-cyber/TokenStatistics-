import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: WidgetSettings!
    private var usageService: UsageService!
    private var codexMonitorService: CodexLiveMonitorService!
    private var tokenHistoryService: TokenHistoryService!
    private var launchAgentManager: LaunchAgentManager!
    private var widgetController: DesktopWidgetController!
    private var settingsPanelController: SettingsPanelController!
    private var calendarPanelController: TokenCalendarPanelController!
    private var menuBarController: MenuBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent duplicate widget instances if user launches the app again
        if let bundleID = Bundle.main.bundleIdentifier {
            let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0 != NSRunningApplication.current }
            for running in existing {
                running.terminate()
            }
        }

        // Keep app out of Dock — behave purely as a native macOS Desktop Widget + Menu Bar plugin
        NSApp.setActivationPolicy(.accessory)

        settings = WidgetSettings()
        usageService = UsageService(settings: settings)
        codexMonitorService = CodexLiveMonitorService()
        tokenHistoryService = TokenHistoryService()
        launchAgentManager = LaunchAgentManager()

        widgetController = DesktopWidgetController(
            service: usageService,
            codexMonitor: codexMonitorService,
            tokenHistory: tokenHistoryService,
            settings: settings,
            onOpenCalendar: { [weak self] in
                self?.settingsPanelController?.close()
                self?.calendarPanelController?.toggle()
            },
            onOpenSettingsPopover: { [weak self] in
                self?.calendarPanelController?.close()
                self?.settingsPanelController?.toggle()
            }
        )

        settingsPanelController = SettingsPanelController(
            service: usageService,
            settings: settings,
            launchAgent: launchAgentManager,
            widgetFrameProvider: { [weak self] in
                self?.widgetController?.currentFrame()
            },
            onResetPosition: { [weak self] in
                self?.widgetController?.resetToDefaultPosition()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )

        calendarPanelController = TokenCalendarPanelController(
            tokenHistory: tokenHistoryService,
            settings: settings,
            widgetFrameProvider: { [weak self] in
                self?.widgetController?.currentFrame()
            }
        )

        menuBarController = MenuBarController(
            service: usageService,
            codexMonitor: codexMonitorService,
            tokenHistory: tokenHistoryService,
            settings: settings,
            launchAgent: launchAgentManager,
            onOpenCalendar: { [weak self] in
                self?.settingsPanelController?.close()
                self?.calendarPanelController?.show()
            },
            onOpenFloatingSettings: { [weak self] in
                self?.calendarPanelController?.close()
                self?.settingsPanelController?.show()
            },
            onResetPosition: { [weak self] in
                self?.widgetController?.resetToDefaultPosition()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !settings.showDesktopWidget {
            settings.showDesktopWidget = true
        }
        settingsPanelController?.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}
