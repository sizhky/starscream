import AppKit

/// Draws nothing itself: it places the halo cards of one screen.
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
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(duration: TimeInterval, color: NSColor) {
        setFrame(screen?.frame ?? frame, display: true)
        orderFrontRegardless()
    }

    func hide() {
        cardPanel.orderOut(nil)
        orderOut(nil)
    }

    override func close() {
        cardPanel.close()
        super.close()
    }
}
