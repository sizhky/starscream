import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = HaloPreferences()
    private let haloController = HaloController()
    private let interactionMonitor = CodexInteractionMonitor()
    private let eventMonitor = CodexEventMonitor(
        sources: [LocalHTTPCompletionSource()]
    )
    private var statusItem: NSStatusItem!
    private var enableItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var durationItems: [NSMenuItem] = []
    private var hideWhenCodexIsNotRunning: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureMenu()
        eventMonitor.onCodexCompletion = { [weak self] in self?.showHalo() }
        interactionMonitor.onInteraction = { [weak self] in
            self?.hideHalo()
        }
        eventMonitor.onError = { [weak self] error in
            self?.statusItem.button?.toolTip = "Local trigger failed: \(error)"
        }
        eventMonitor.start()
        interactionMonitor.requestPermission()
        enableLoginIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        eventMonitor.stop()
        interactionMonitor.stop()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.scheme == "codexhalo" && $0.host == "show" }) {
            showHalo()
        }
    }

    @objc private func testHalo() {
        showHalo()
    }

    @objc private func toggleEnabled() {
        preferences.enabled.toggle()
        enableItem.state = preferences.enabled ? .on : .off
    }

    @objc private func selectDuration(_ sender: NSMenuItem) {
        preferences.duration = sender.representedObject as? Double ?? 3
        updateDurationMenu()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            presentAlert(title: "Could not change login setting", message: error.localizedDescription)
        }
        updateLoginMenu()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func showHalo() {
        guard preferences.enabled else { return }
        hideWhenCodexIsNotRunning?.cancel()
        hideWhenCodexIsNotRunning = nil
        haloController.showHalo(duration: preferences.duration)
        if interactionMonitor.isCodexRunning {
            interactionMonitor.start()
        } else {
            interactionMonitor.stop()
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.hideHalo()
                }
            }
            hideWhenCodexIsNotRunning = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: item)
        }
    }

    private func hideHalo() {
        hideWhenCodexIsNotRunning?.cancel()
        hideWhenCodexIsNotRunning = nil
        interactionMonitor.stop()
        haloController.hideHalo()
    }

    private func configureMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(
            systemSymbolName: "circle.dashed.inset.filled",
            accessibilityDescription: "Codex Halo"
        )
        statusItem.button?.toolTip = "Codex Halo — listening on 127.0.0.1:19421"

        let menu = NSMenu()
        menu.addItem(withTitle: "Test Halo", action: #selector(testHalo), keyEquivalent: "t")

        enableItem = menu.addItem(
            withTitle: "Enable Halo",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enableItem.state = preferences.enabled ? .on : .off

        let durationMenu = NSMenu()
        durationItems = [1.0, 3.0, 5.0, 8.0].map { duration in
            let item = durationMenu.addItem(
                withTitle: "\(Int(duration)) seconds",
                action: #selector(selectDuration(_:)),
                keyEquivalent: ""
            )
            item.representedObject = duration
            return item
        }
        let durationItem = NSMenuItem(title: "Halo Duration", action: nil, keyEquivalent: "")
        durationItem.submenu = durationMenu
        menu.addItem(durationItem)
        updateDurationMenu()

        loginItem = menu.addItem(
            withTitle: "Start at Login",
            action: #selector(toggleLogin),
            keyEquivalent: ""
        )
        updateLoginMenu()
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(quit), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func updateDurationMenu() {
        durationItems.forEach {
            $0.state = ($0.representedObject as? Double) == preferences.duration ? .on : .off
        }
    }

    private func updateLoginMenu() {
        loginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func enableLoginIfNeeded() {
        guard SMAppService.mainApp.status == .notRegistered else { return }
        do {
            try SMAppService.mainApp.register()
        } catch {
            statusItem.button?.toolTip = "Codex Halo — enable Start at Login from the menu"
        }
        updateLoginMenu()
    }

    private func presentAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}
