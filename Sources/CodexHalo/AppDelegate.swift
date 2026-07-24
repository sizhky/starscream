import AppKit
import CodexHaloCore
import OSLog
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(
        subsystem: "com.yeshwanth.CodexHalo",
        category: "pending-applications"
    )
    private let preferences = HaloPreferences()
    private let haloController = HaloController()
    private let interactionMonitor = ApplicationInteractionMonitor()
    private let eventMonitor = CodexEventMonitor(
        sources: [LocalHTTPCompletionSource()]
    )
    private var statusItem: NSStatusItem!
    private var enableItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var durationItems: [NSMenuItem] = []
    private var applicationMenu = NSMenu()
    private var pendingApplications = PendingApplications()
    private var cycleWorkItem: DispatchWorkItem?
    private var notRunningWorkItems: [String: DispatchWorkItem] = [:]
    private var colorApplicationIdentifier: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureMenu()
        eventMonitor.onCodexCompletion = { [weak self] bundleIdentifier in
            self?.showHalo(for: bundleIdentifier)
        }
        interactionMonitor.onInteraction = { [weak self] bundleIdentifier in
            self?.clearHalo(for: bundleIdentifier)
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
        for url in urls where url.scheme == "codexhalo" && url.host == "show" {
            let bundleIdentifier = URLComponents(
                url: url,
                resolvingAgainstBaseURL: false
            )?.queryItems?.first(where: { $0.name == "app" })?.value
            showHalo(for: bundleIdentifier)
        }
    }

    @objc private func testHalo() {
        showHalo(for: preferences.applications.first?.bundleIdentifier)
    }

    @objc private func toggleEnabled() {
        preferences.enabled.toggle()
        enableItem.state = preferences.enabled ? .on : .off
        if !preferences.enabled { clearAllHalos() }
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

    @objc private func testApplication(_ sender: NSMenuItem) {
        guard let bundleIdentifier = sender.representedObject as? String else { return }
        showHalo(for: bundleIdentifier)
    }

    @objc private func chooseApplicationColor(_ sender: NSMenuItem) {
        guard let bundleIdentifier = sender.representedObject as? String,
              let application = preferences.application(bundleIdentifier: bundleIdentifier)
        else {
            return
        }
        colorApplicationIdentifier = bundleIdentifier
        let panel = NSColorPanel.shared
        panel.color = application.color
        panel.showsAlpha = false
        panel.setTarget(self)
        panel.setAction(#selector(applicationColorChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func applicationColorChanged(_ sender: NSColorPanel) {
        guard let bundleIdentifier = colorApplicationIdentifier else { return }
        preferences.applications = preferences.applications.map {
            $0.bundleIdentifier == bundleIdentifier ? $0.withColor(sender.color) : $0
        }
        if pendingApplications.current == bundleIdentifier {
            showCurrentApplication()
        }
    }

    @objc private func removeApplication(_ sender: NSMenuItem) {
        guard let bundleIdentifier = sender.representedObject as? String else { return }
        clearHalo(for: bundleIdentifier)
        preferences.applications.removeAll {
            $0.bundleIdentifier == bundleIdentifier
        }
        rebuildApplicationMenu()
    }

    @objc private func addApplications() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Enable"
        guard panel.runModal() == .OK else { return }

        var applications = preferences.applications
        for url in panel.urls {
            guard let bundle = Bundle(url: url),
                  let bundleIdentifier = bundle.bundleIdentifier,
                  !applications.contains(where: {
                      $0.bundleIdentifier == bundleIdentifier
                  })
            else {
                continue
            }
            let name = bundle.object(
                forInfoDictionaryKey: "CFBundleDisplayName"
            ) as? String ?? url.deletingPathExtension().lastPathComponent
            applications.append(
                HaloApplication(
                    name: name,
                    bundleIdentifier: bundleIdentifier,
                    colorComponents: nextColorComponents(applications.count)
                )
            )
        }
        preferences.applications = applications
        rebuildApplicationMenu()
    }

    private func showHalo(for requestedBundleIdentifier: String?) {
        guard preferences.enabled,
              let bundleIdentifier = requestedBundleIdentifier
                ?? preferences.applications.first?.bundleIdentifier,
              preferences.application(bundleIdentifier: bundleIdentifier) != nil
        else {
            return
        }
        pendingApplications.add(bundleIdentifier)
        let pendingAfterShow = pendingApplications.bundleIdentifiers.joined(
            separator: ","
        )
        logger.debug(
            "show \(bundleIdentifier, privacy: .public); pending \(pendingAfterShow, privacy: .public)"
        )
        if !interactionMonitor.isApplicationRunning(bundleIdentifier) {
            notRunningWorkItems[bundleIdentifier]?.cancel()
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.clearHalo(for: bundleIdentifier)
                }
            }
            notRunningWorkItems[bundleIdentifier] = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: item)
        }
        refreshInteractionMonitor()
        showCurrentApplication()
    }

    private func clearHalo(for bundleIdentifier: String) {
        notRunningWorkItems[bundleIdentifier]?.cancel()
        notRunningWorkItems[bundleIdentifier] = nil
        guard pendingApplications.remove(bundleIdentifier) else { return }
        let pendingAfterClear = pendingApplications.bundleIdentifiers.joined(
            separator: ","
        )
        logger.debug(
            "clear \(bundleIdentifier, privacy: .public); pending \(pendingAfterClear, privacy: .public)"
        )
        refreshInteractionMonitor()
        if pendingApplications.isEmpty {
            cycleWorkItem?.cancel()
            cycleWorkItem = nil
            haloController.hideHalo()
        } else {
            showCurrentApplication()
        }
    }

    private func clearAllHalos() {
        cycleWorkItem?.cancel()
        cycleWorkItem = nil
        notRunningWorkItems.values.forEach { $0.cancel() }
        notRunningWorkItems = [:]
        pendingApplications = PendingApplications()
        interactionMonitor.stop()
        haloController.hideHalo()
    }

    private func showCurrentApplication() {
        guard let bundleIdentifier = pendingApplications.current,
              let application = preferences.application(
                bundleIdentifier: bundleIdentifier
              )
        else {
            return
        }
        haloController.showHalo(
            duration: preferences.duration,
            color: application.color
        )
        cycleWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.pendingApplications.isEmpty else { return }
                self.pendingApplications.advance()
                self.showCurrentApplication()
            }
        }
        cycleWorkItem = item
        DispatchQueue.main.asyncAfter(
            deadline: .now() + preferences.duration,
            execute: item
        )
    }

    private func refreshInteractionMonitor() {
        let running = Set(pendingApplications.bundleIdentifiers.filter {
            interactionMonitor.isApplicationRunning($0)
        })
        interactionMonitor.start(bundleIdentifiers: running)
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

        let settingsMenu = NSMenu()
        let applicationsItem = NSMenuItem(
            title: "Applications",
            action: nil,
            keyEquivalent: ""
        )
        applicationsItem.submenu = applicationMenu
        settingsMenu.addItem(applicationsItem)
        rebuildApplicationMenu()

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
        let durationItem = NSMenuItem(
            title: "Cycle Duration",
            action: nil,
            keyEquivalent: ""
        )
        durationItem.submenu = durationMenu
        settingsMenu.addItem(durationItem)
        updateDurationMenu()

        loginItem = NSMenuItem(
            title: "Start at Login",
            action: #selector(toggleLogin),
            keyEquivalent: ""
        )
        settingsMenu.addItem(loginItem)
        updateLoginMenu()
        let settingsItem = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        settingsItem.submenu = settingsMenu
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(quit), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func updateDurationMenu() {
        durationItems.forEach {
            $0.state = ($0.representedObject as? Double) == preferences.duration ? .on : .off
        }
    }

    private func rebuildApplicationMenu() {
        applicationMenu.removeAllItems()
        for application in preferences.applications {
            let submenu = NSMenu()
            let testItem = submenu.addItem(
                withTitle: "Test Halo",
                action: #selector(testApplication(_:)),
                keyEquivalent: ""
            )
            testItem.representedObject = application.bundleIdentifier
            let colorItem = submenu.addItem(
                withTitle: "Choose Color…",
                action: #selector(chooseApplicationColor(_:)),
                keyEquivalent: ""
            )
            colorItem.representedObject = application.bundleIdentifier
            submenu.addItem(.separator())
            let removeItem = submenu.addItem(
                withTitle: "Disable",
                action: #selector(removeApplication(_:)),
                keyEquivalent: ""
            )
            removeItem.representedObject = application.bundleIdentifier

            let item = NSMenuItem(
                title: application.name,
                action: nil,
                keyEquivalent: ""
            )
            item.state = .on
            item.submenu = submenu
            applicationMenu.addItem(item)
        }
        if !preferences.applications.isEmpty {
            applicationMenu.addItem(.separator())
        }
        applicationMenu.addItem(
            withTitle: "Add Applications…",
            action: #selector(addApplications),
            keyEquivalent: ""
        )
    }

    private func nextColorComponents(_ index: Int) -> [Double] {
        let colors: [[Double]] = [
            [0.18, 1.0, 0.38, 1.0],
            [0.85, 0.36, 0.20, 1.0],
            [0.15, 0.75, 1.0, 1.0],
            [0.88, 0.25, 0.95, 1.0],
            [1.0, 0.78, 0.12, 1.0],
        ]
        return colors[index % colors.count]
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
