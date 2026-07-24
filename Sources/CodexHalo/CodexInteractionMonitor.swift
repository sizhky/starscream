import AppKit
import ApplicationServices

@MainActor
final class CodexInteractionMonitor: NSObject {
    var onInteraction: (() -> Void)?
    var isCodexRunning: Bool { !codexApplications().isEmpty }

    private var eventMonitor: Any?
    private var observingTermination = false

    func requestPermission() {
        let options = [
            "AXTrustedCheckOptionPrompt": true,
        ] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        stop()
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
            selector: #selector(applicationTerminated(_:)),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )
        observingTermination = true
    }

    func stop() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        if observingTermination {
            NSWorkspace.shared.notificationCenter.removeObserver(
                self,
                name: NSWorkspace.didTerminateApplicationNotification,
                object: nil
            )
            observingTermination = false
        }
    }

    @objc private func applicationTerminated(_ notification: Notification) {
        guard let application = notification.userInfo?[
            NSWorkspace.applicationUserInfoKey
        ] as? NSRunningApplication else {
            return
        }
        if isCodex(application) {
            finish()
        }
    }

    private func handle(type: NSEvent.EventType, location: CGPoint?) {
        switch type {
        case .keyDown:
            if let frontmost = NSWorkspace.shared.frontmostApplication,
               isCodex(frontmost) {
                finish()
            }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            if let location, isInsideCodexWindow(location) {
                finish()
            }
        default:
            break
        }
    }

    private func finish() {
        stop()
        onInteraction?()
    }

    private func isInsideCodexWindow(_ location: CGPoint) -> Bool {
        let processIdentifiers = Set(codexApplications().map(\.processIdentifier))
        guard !processIdentifiers.isEmpty,
              let windowList = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]]
        else {
            return false
        }
        return windowList.contains { window in
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t,
                  processIdentifiers.contains(owner),
                  let layer = window[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else {
                return false
            }
            return frame.contains(location)
        }
    }

    private func codexApplications() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter(isCodex)
    }

    private func isCodex(_ application: NSRunningApplication) -> Bool {
        guard application.activationPolicy == .regular else { return false }
        let name = application.localizedName?.lowercased()
        let appName = application.bundleURL?.lastPathComponent.lowercased()
        return name == "codex"
            || name == "chatgpt"
            || appName == "codex.app"
            || appName == "chatgpt.app"
    }
}
