import AppKit

final class HaloWindow: NSWindow {
    let cardPanel = HaloCardPanel()

    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .screenSaver
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle,
        ]
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = HaloView(frame: NSRect(origin: .zero, size: screen.frame.size))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(duration: TimeInterval, color: NSColor) {
        rejoinAllSpaces()
        setFrame(screen?.frame ?? frame, display: true)
        orderFrontRegardless()
        (contentView as? HaloView)?.setColor(color)
        (contentView as? HaloView)?.show(duration: duration)
    }

    func hide() {
        (contentView as? HaloView)?.stop()
        cardPanel.orderOut(nil)
        orderOut(nil)
    }

    /// Sets the collection behavior again so the window server puts the
    /// window back on every desktop, then shows the visible windows here.
    func rejoinAllSpaces() {
        for window in [self, cardPanel] as [NSWindow] {
            let behavior = window.collectionBehavior
            window.collectionBehavior = []
            window.collectionBehavior = behavior
            if window.isVisible { window.orderFrontRegardless() }
        }
    }

    override func close() {
        cardPanel.close()
        super.close()
    }
}
