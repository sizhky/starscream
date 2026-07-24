import AppKit

@MainActor
final class HaloController {
    private var windows: [CGDirectDisplayID: HaloWindow] = [:]
    private var screenObserver: NSObjectProtocol?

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
        reconcileScreens()
    }

    func showHalo(duration: TimeInterval, color: NSColor) {
        reconcileScreens()
        windows.values.forEach { $0.show(duration: duration, color: color) }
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
                windows[id] = HaloWindow(screen: screen)
            }
        }
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
