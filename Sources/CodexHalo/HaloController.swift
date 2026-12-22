import AppKit
import OSLog

@MainActor
final class HaloController {
    private var windows: [CGDirectDisplayID: HaloWindow] = [:]
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
    private var shownHalo: (duration: TimeInterval, color: NSColor)?
    private var shownCards: (cards: [HaloCard], currentKey: String?)?
    private let logger = Logger(subsystem: "com.yeshwanth.CodexHalo", category: "spaces")
    var onGo: ((String) -> Void)?
    var onDismiss: ((String) -> Void)?
    var onSnooze: ((String) -> Void)?

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reconcileScreens()
            }
        }
        // macOS can detach a window from all desktops while the app runs; the
        // trigger is not known. A new window joins all desktops again.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.replaceDetachedWindows()
            }
        }
        reconcileScreens()
    }

    func showHalo(duration: TimeInterval, color: NSColor) {
        reconcileScreens()
        shownHalo = (duration, color)
        windows.values.forEach { $0.show(duration: duration, color: color) }
    }

    func showCards(_ cards: [HaloCard], currentKey: String?) {
        shownCards = (cards, currentKey)
        for window in windows.values {
            guard let screen = window.screen else { continue }
            window.cardPanel.show(cards: cards, currentKey: currentKey, on: screen)
        }
    }

    func hideHalo() {
        shownHalo = nil
        shownCards = nil
        windows.values.forEach { $0.hide() }
    }

    private func replaceDetachedWindows() {
        let detached = windows.filter { $0.value.isVisible && !$0.value.isOnActiveSpace }
        guard !detached.isEmpty else { return }
        logger.notice("Replacing \(detached.count) halo windows detached from the active desktop")
        for (id, window) in detached {
            window.close()
            windows[id] = nil
        }
        if let halo = shownHalo { showHalo(duration: halo.duration, color: halo.color) }
        if let cards = shownCards { showCards(cards.cards, currentKey: cards.currentKey) }
    }

    private func reconcileScreens() {
        let screens = Dictionary(
            uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
                screen.displayID.map { ($0, screen) }
            }
        )
        for (id, window) in windows where screens[id] == nil {
            window.close()
            windows[id] = nil
        }
        for (id, screen) in screens {
            if let window = windows[id] {
                window.setFrame(screen.frame, display: true)
            } else {
                let window = HaloWindow(screen: screen)
                window.cardPanel.onGo = { [weak self] key in self?.onGo?(key) }
                window.cardPanel.onDismiss = { [weak self] key in self?.onDismiss?(key) }
                window.cardPanel.onSnooze = { [weak self] key in self?.onSnooze?(key) }
                windows[id] = window
            }
        }
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
