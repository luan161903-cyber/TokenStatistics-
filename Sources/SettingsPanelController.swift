import AppKit
import SwiftUI

@MainActor
final class FloatingSettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

@MainActor
final class SettingsPanelController: NSObject {
    private let service: UsageService
    private let settings: WidgetSettings
    private let launchAgent: LaunchAgentManager
    private let widgetFrameProvider: () -> NSRect?
    private let onResetPosition: () -> Void
    private let onQuit: () -> Void

    private var panel: FloatingSettingsPanel?
    private var hostingView: NSHostingView<FloatingSettingsRootView>?

    init(
        service: UsageService,
        settings: WidgetSettings,
        launchAgent: LaunchAgentManager,
        widgetFrameProvider: @escaping () -> NSRect?,
        onResetPosition: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.service = service
        self.settings = settings
        self.launchAgent = launchAgent
        self.widgetFrameProvider = widgetFrameProvider
        self.onResetPosition = onResetPosition
        self.onQuit = onQuit
        super.init()
    }

    func toggle() {
        if let panel, panel.isVisible {
            panel.orderOut(nil)
            return
        }
        show()
    }

    func show() {
        if panel == nil {
            buildPanel()
        }
        guard let panel, let hostingView else { return }

        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize
        let targetOrigin = computeNotchSafeOrigin(for: size)
        panel.setFrame(NSRect(origin: targetOrigin, size: size), display: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func buildPanel() {
        let rootView = FloatingSettingsRootView(
            service: service,
            settings: settings,
            launchAgent: launchAgent,
            onResetPosition: onResetPosition,
            onClose: { [weak self] in
                self?.close()
            },
            onQuit: onQuit
        )

        let hosting = NSHostingView(rootView: rootView)
        self.hostingView = hosting

        let initialSize = hosting.fittingSize
        let panel = FloatingSettingsPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = true
        panel.level = .normal
        panel.collectionBehavior = [.moveToActiveSpace]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        self.panel = panel
    }

    /// Places the settings panel cleanly beside the desktop widget, strictly inside
    /// `screen.visibleFrame` so it NEVER collides with the MacBook Air notch or menu bar.
    private func computeNotchSafeOrigin(for panelSize: NSSize) -> NSPoint {
        let widgetFrame = widgetFrameProvider()
        let targetScreen: NSScreen? = {
            if let wf = widgetFrame {
                return NSScreen.screens.first { $0.frame.intersects(wf) }
            }
            return NSScreen.main ?? NSScreen.screens.first
        }()

        // `visibleFrame` on notched MacBook Air / Pro already excludes the menu bar + camera notch and Dock.
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 860)
        let pad: CGFloat = 14
        let gap: CGFloat = 12

        var origin: NSPoint
        if let wf = widgetFrame {
            // Prefer opening beside the widget (right side if widget is on left half, else left side)
            let openOnRight = wf.midX <= visible.midX
            let candidateX = openOnRight ? (wf.maxX + gap) : (wf.minX - panelSize.width - gap)
            // Align top edge with widget top edge
            let candidateY = wf.maxY - panelSize.height
            origin = NSPoint(x: candidateX, y: candidateY)
        } else {
            // Center comfortably in the safe visible area, well below the notch
            origin = NSPoint(
                x: visible.midX - panelSize.width / 2,
                y: visible.midY - panelSize.height / 2
            )
        }

        // Strict clamp inside notch-safe visibleFrame
        let minX = visible.minX + pad
        let maxX = max(minX, visible.maxX - panelSize.width - pad)
        let minY = visible.minY + pad
        let maxY = max(minY, visible.maxY - panelSize.height - pad)

        origin.x = min(max(origin.x, minX), maxX)
        origin.y = min(max(origin.y, minY), maxY)
        return origin
    }
}
