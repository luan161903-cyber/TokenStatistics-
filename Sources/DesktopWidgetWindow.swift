import AppKit
import Combine
import SwiftUI

@MainActor
final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { false }
}

@MainActor
final class DesktopWidgetPanel: NSPanel {
    var onDragFinished: ((NSPoint) -> Void)?
    var isDragLocked: Bool = false

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isDragLocked {
            // Keep top-right toolbar (refresh + "..." menu) strictly click-through so Menu opens immediately
            let loc = event.locationInWindow
            let inTopRightToolbar = loc.x >= (frame.width - 76) && loc.y >= (frame.height - 42)
            if !inTopRightToolbar {
                handlePotentialDrag(downEvent: event)
                return
            }
        }
        super.sendEvent(event)
    }

    private func handlePotentialDrag(downEvent: NSEvent) {
        let startMouse = NSEvent.mouseLocation
        let startOrigin = frame.origin
        var didDrag = false

        while true {
            guard let next = NSApp.nextEvent(
                matching: [.leftMouseDragged, .leftMouseUp],
                until: .distantFuture,
                inMode: .eventTracking,
                dequeue: true
            ) else {
                break
            }

            switch next.type {
            case .leftMouseDragged:
                let current = NSEvent.mouseLocation
                let dx = current.x - startMouse.x
                let dy = current.y - startMouse.y
                if didDrag || hypot(dx, dy) > 3.0 {
                    didDrag = true
                    setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
                }

            case .leftMouseUp:
                if didDrag {
                    onDragFinished?(frame.origin)
                } else {
                    // Pure click (e.g. clicking "今日 Token" bar): replay down + up cleanly to SwiftUI
                    super.sendEvent(downEvent)
                    super.sendEvent(next)
                }
                return

            default:
                break
            }
        }
    }
}

@MainActor
final class DesktopWidgetController: NSObject, NSWindowDelegate {
    private let service: UsageService
    private let codexMonitor: CodexLiveMonitorService
    private let tokenHistory: TokenHistoryService
    private let settings: WidgetSettings
    private let onOpenCalendar: () -> Void
    private let onOpenSettingsPopover: () -> Void

    private var panel: DesktopWidgetPanel?
    private var hostingView: DraggableHostingView<DesktopWidgetView>?
    private var cancellables = Set<AnyCancellable>()

    init(
        service: UsageService,
        codexMonitor: CodexLiveMonitorService,
        tokenHistory: TokenHistoryService,
        settings: WidgetSettings,
        onOpenCalendar: @escaping () -> Void,
        onOpenSettingsPopover: @escaping () -> Void
    ) {
        self.service = service
        self.codexMonitor = codexMonitor
        self.tokenHistory = tokenHistory
        self.settings = settings
        self.onOpenCalendar = onOpenCalendar
        self.onOpenSettingsPopover = onOpenSettingsPopover
        super.init()

        buildPanel()
        bindSettings()
        applyVisibility(settings.showDesktopWidget)
    }

    private func buildPanel() {
        let rootView = DesktopWidgetView(
            service: service,
            codexMonitor: codexMonitor,
            tokenHistory: tokenHistory,
            settings: settings,
            onOpenCalendar: onOpenCalendar,
            onOpenSettingsPopover: onOpenSettingsPopover,
            onHideWidget: { [weak self] in
                self?.settings.showDesktopWidget = false
            }
        )

        let hosting = DraggableHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        self.hostingView = hosting

        let initialSize = hosting.fittingSize
        let panel = DesktopWidgetPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = hosting
        panel.onDragFinished = { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            let clamped = self.clampFrameToVisibleScreen(panel.frame)
            if clamped.origin != panel.frame.origin {
                panel.setFrameOrigin(clamped.origin)
            }
            self.settings.saveOrigin(clamped.origin)
        }

        self.panel = panel
        applyLockState(settings.isPositionLocked)
        applyWindowLevel(settings.windowLevelMode)
        restoreOrPlaceDefaultPosition()
    }

    private func bindSettings() {
        // Note: Combine @Published emits on willSet, so always consume the emitted newValue directly!
        settings.$isPositionLocked
            .sink { [weak self] isLocked in
                self?.applyLockState(isLocked)
            }
            .store(in: &cancellables)

        settings.$windowLevelMode
            .sink { [weak self] mode in
                self?.applyWindowLevel(mode)
            }
            .store(in: &cancellables)

        settings.$showDesktopWidget
            .sink { [weak self] isVisible in
                self?.applyVisibility(isVisible)
            }
            .store(in: &cancellables)

        // Resize panel cleanly whenever content height/width changes
        Publishers.CombineLatest4(
            settings.$layoutMode,
            settings.$platformFilter,
            service.$usageData,
            service.$codexData
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.resizeToFitContent()
        }
        .store(in: &cancellables)

        Publishers.CombineLatest(
            service.$antigravityError,
            service.$codexError
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _ in
            self?.resizeToFitContent()
        }
        .store(in: &cancellables)

        codexMonitor.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.resizeToFitContent()
            }
            .store(in: &cancellables)
    }

    private func applyLockState(_ isLocked: Bool) {
        guard let panel else { return }
        panel.isDragLocked = isLocked
        // Always disable implicit AppKit dragging so our explicit eventTracking loop is the sole authority
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
    }

    private func applyWindowLevel(_ mode: WindowLevelMode) {
        guard let panel else { return }
        switch mode {
        case .desktop:
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            panel.level = NSWindow.Level(rawValue: desktopLevel)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            if panel.isVisible {
                panel.orderBack(nil)
            }
        case .floating:
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            if panel.isVisible {
                panel.orderFront(nil)
            }
        }
    }

    private func applyVisibility(_ isVisible: Bool) {
        guard let panel else { return }
        if isVisible {
            resizeToFitContent()
            if settings.windowLevelMode == .desktop {
                panel.orderBack(nil)
            } else {
                panel.orderFront(nil)
            }
        } else {
            panel.orderOut(nil)
        }
    }

    func currentFrame() -> NSRect? {
        guard let panel, panel.isVisible else { return nil }
        return panel.frame
    }

    func resizeToFitContent() {
        guard let panel, let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let newSize = hostingView.fittingSize
        guard newSize.width > 10, newSize.height > 10 else { return }

        // Keep top-left corner anchored while resizing vertically
        var frame = panel.frame
        let oldTop = frame.maxY
        frame.size = newSize
        frame.origin.y = oldTop - newSize.height
        let clamped = clampFrameToVisibleScreen(frame)
        panel.setFrame(clamped, display: true, animate: false)
    }

    func resetToDefaultPosition() {
        guard let panel else { return }
        resizeToFitContent()
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 24
        let size = panel.frame.size
        let origin = NSPoint(
            x: visible.maxX - size.width - margin,
            y: visible.maxY - size.height - margin
        )
        panel.setFrameOrigin(origin)
        settings.saveOrigin(origin)
        if !settings.showDesktopWidget {
            settings.showDesktopWidget = true
        }
    }

    private func restoreOrPlaceDefaultPosition() {
        guard let panel else { return }
        if let saved = settings.savedOrigin {
            let candidate = NSRect(origin: saved, size: panel.frame.size)
            panel.setFrame(clampFrameToVisibleScreen(candidate), display: false)
        } else {
            resetToDefaultPosition()
        }
    }

    private func clampFrameToVisibleScreen(_ frame: NSRect) -> NSRect {
        let matchingScreen = NSScreen.screens.first { screen in
            screen.visibleFrame.intersects(frame)
        } ?? NSScreen.main ?? NSScreen.screens.first

        guard let visible = matchingScreen?.visibleFrame else { return frame }
        var adjusted = frame
        let minX = visible.minX + 8
        let maxX = max(minX, visible.maxX - adjusted.width - 8)
        let minY = visible.minY + 8
        let maxY = max(minY, visible.maxY - adjusted.height - 8)

        adjusted.origin.x = min(max(adjusted.origin.x, minX), maxX)
        adjusted.origin.y = min(max(adjusted.origin.y, minY), maxY)
        return adjusted
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        settings.saveOrigin(panel.frame.origin)
    }
}
