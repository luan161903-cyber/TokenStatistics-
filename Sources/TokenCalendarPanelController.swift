import AppKit
import SwiftUI

@MainActor
final class FloatingCalendarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }
}

@MainActor
final class TokenCalendarPanelController: NSObject {
    private let tokenHistory: TokenHistoryService
    private let settings: WidgetSettings
    private let widgetFrameProvider: () -> NSRect?

    private var panel: FloatingCalendarPanel?
    private var hostingView: NSHostingView<TokenCalendarRootView>?

    init(
        tokenHistory: TokenHistoryService,
        settings: WidgetSettings,
        widgetFrameProvider: @escaping () -> NSRect?
    ) {
        self.tokenHistory = tokenHistory
        self.settings = settings
        self.widgetFrameProvider = widgetFrameProvider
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
        tokenHistory.refresh()
        if panel == nil {
            buildPanel()
        }
        guard let panel, let hostingView else { return }

        hostingView.layoutSubtreeIfNeeded()
        let size = hostingView.fittingSize
        let origin = computeNotchSafeOrigin(for: size)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        panel?.orderOut(nil)
    }

    private func buildPanel() {
        let rootView = TokenCalendarRootView(
            tokenHistory: tokenHistory,
            settings: settings,
            onClose: { [weak self] in
                self?.close()
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        self.hostingView = hosting

        let initialSize = hosting.fittingSize
        let panel = FloatingCalendarPanel(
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

    private func computeNotchSafeOrigin(for panelSize: NSSize) -> NSPoint {
        let widgetFrame = widgetFrameProvider()
        let targetScreen: NSScreen? = {
            if let wf = widgetFrame {
                return NSScreen.screens.first { $0.frame.intersects(wf) }
            }
            return NSScreen.main ?? NSScreen.screens.first
        }()

        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 860)
        let pad: CGFloat = 14
        let gap: CGFloat = 12

        var origin: NSPoint
        if let wf = widgetFrame {
            let openOnRight = wf.midX <= visible.midX
            let candidateX = openOnRight ? (wf.maxX + gap) : (wf.minX - panelSize.width - gap)
            let candidateY = wf.maxY - panelSize.height
            origin = NSPoint(x: candidateX, y: candidateY)
        } else {
            origin = NSPoint(
                x: visible.midX - panelSize.width / 2,
                y: visible.midY - panelSize.height / 2
            )
        }

        let minX = visible.minX + pad
        let maxX = max(minX, visible.maxX - panelSize.width - pad)
        let minY = visible.minY + pad
        let maxY = max(minY, visible.maxY - panelSize.height - pad)

        origin.x = min(max(origin.x, minX), maxX)
        origin.y = min(max(origin.y, minY), maxY)
        return origin
    }
}
