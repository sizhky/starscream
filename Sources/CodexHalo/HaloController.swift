import AppKit

@MainActor
final class HaloController {
    private var windows: [CGDirectDisplayID: HaloWindow] = [:]
    private var screenObserver: NSObjectProtocol?
    private var spaceObserver: NSObjectProtocol?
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
        // The windows can drop off other desktops while the app runs; the
        // trigger is not known. Re-register them on each desktop change.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.windows.values.forEach { $0.rejoinAllSpaces() }
            }
        }
        reconcileScreens()
    }

    func showHalo(duration: TimeInterval, color: NSColor) {
        reconcileScreens()
        windows.values.forEach { $0.show(duration: duration, color: color) }
    }

    func showCards(_ cards: [HaloCard], currentKey: String?) {
        for window in windows.values {
            guard let screen = window.screen else { continue }
            window.cardPanel.show(cards: cards, currentKey: currentKey, on: screen)
        }
    }

    func hideHalo() {
        windows.values.forEach { $0.hide() }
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
