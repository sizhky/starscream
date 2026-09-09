import AppKit
import ApplicationServices
import CodexHaloCore

@MainActor
final class ApplicationInteractionMonitor: NSObject {
    var onInteraction: ((String) -> Void)?

    private var eventMonitor: Any?
    private var observingWorkspace = false
    private var bundleIdentifiers: Set<String> = []

    func isApplicationRunning(_ bundleIdentifier: String) -> Bool {
        !applications(bundleIdentifier: bundleIdentifier).isEmpty
    }

    func requestPermission() {
        let options = [
            "AXTrustedCheckOptionPrompt": true,
        ] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    func start(bundleIdentifiers: Set<String>) {
        stop()
        guard !bundleIdentifiers.isEmpty else { return }
        self.bundleIdentifiers = bundleIdentifiers
        let events: NSEvent.EventTypeMask = [
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown,
            .scrollWheel,
            .keyDown,
        ]
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) {
            [weak self] event in
            let type = event.type
            let location = event.cgEvent?.location
            DispatchQueue.main.async {
                self?.handle(type: type, location: location)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(applicationChanged(_:)),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(applicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        observingWorkspace = true
    }

    func stop() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        if observingWorkspace {
            NSWorkspace.shared.notificationCenter.removeObserver(
                self,
                name: NSWorkspace.didTerminateApplicationNotification,
                object: nil
            )
            NSWorkspace.shared.notificationCenter.removeObserver(
                self,
                name: NSWorkspace.didActivateApplicationNotification,
                object: nil
            )
            observingWorkspace = false
        }
        bundleIdentifiers = []
    }

    /// The application quit, or the user brought it to the front.
    ///
    /// Command-Tab never reaches a global key monitor, because the switcher
    /// takes those keys. Activation reports the same fact as a click: the user
    /// turned to the application.
    @objc private func applicationChanged(_ notification: Notification) {
        guard let application = notification.userInfo?[
            NSWorkspace.applicationUserInfoKey
        ] as? NSRunningApplication,
              let bundleIdentifier = application.bundleIdentifier,
              bundleIdentifiers.contains(bundleIdentifier)
        else {
            return
        }
        onInteraction?(bundleIdentifier)
    }

    private func handle(type: NSEvent.EventType, location: CGPoint?) {
        switch type {
        case .keyDown:
            if let frontmost = NSWorkspace.shared.frontmostApplication,
               let bundleIdentifier = frontmost.bundleIdentifier,
               bundleIdentifiers.contains(bundleIdentifier) {
                onInteraction?(bundleIdentifier)
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            if let location,
               let bundleIdentifier = application(at: location) {
                onInteraction?(bundleIdentifier)
            }
        default:
            break
        }
    }

    private func application(at location: CGPoint) -> String? {
        let applicationsByProcess = Dictionary(
            uniqueKeysWithValues: bundleIdentifiers.flatMap { bundleIdentifier in
                applications(bundleIdentifier: bundleIdentifier).map {
                    ($0.processIdentifier, bundleIdentifier)
                }
            }
        )
        guard !applicationsByProcess.isEmpty,
              let windowList = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]]
        else {
            return nil
        }
        return applicationAtPoint(
            location,
            windows: windowList,
            applicationsByProcess: applicationsByProcess
        )
    }

    private func applications(bundleIdentifier: String) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == bundleIdentifier
        }
    }
}
