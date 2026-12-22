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
    private let shortcutMonitor = GlobalShortcutMonitor(hotKeyID: 1)
    private let snoozeShortcutMonitor = GlobalShortcutMonitor(hotKeyID: 2)
    private let eventMonitor = CodexEventMonitor(
        sources: [LocalHTTPCompletionSource()]
    )
    private var statusItem: NSStatusItem!
    private var enableItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var durationItems: [NSMenuItem] = []
    private var shortcutItems: [NSMenuItem] = []
    private var applicationMenu = NSMenu()
    private var pendingHalos = PendingHalos()
    private var cycleWorkItem: DispatchWorkItem?
    private var notRunningWorkItems: [String: DispatchWorkItem] = [:]
    private var snoozeWorkItems: [String: DispatchWorkItem] = [:]
    /// Snooze presses per halo key since its last Go or Dismiss.
    private var snoozeCounts: [String: Int] = [:]
    private static let snoozeMinutes = [2, 4, 8, 10]
    /// Halos that wait for unlock or a typing pause, by key.
    private var deferredHalos: [String: PendingHalo] = [:]
    private var deferredWorkItem: DispatchWorkItem?
    private var reminderWorkItems: [String: DispatchWorkItem] = [:]
    private var mutedUntil: [String: Date] = [:]
    private var lastCompletionSound = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureMenu()
        eventMonitor.onEvent = { [weak self] event in
            switch event {
            case let .show(bundleIdentifier, source, label, kind, color):
                self?.showHalo(for: bundleIdentifier, source: source, label: label, kind: kind, color: color)
            case let .dismiss(source):
                self?.endSnooze(key: source)
                self?.clearHalos { $0.source == source }
            }
        }
        interactionMonitor.onInteraction = { [weak self] bundleIdentifier in
            self?.clearHalos { $0.bundleIdentifier == bundleIdentifier && $0.source == nil }
        }
        eventMonitor.onError = { [weak self] error in
            self?.statusItem.button?.toolTip = "Local trigger failed: \(error)"
        }
        shortcutMonitor.onTrigger = { [weak self] in
            self?.dismissCurrentHalo()
        }
        snoozeShortcutMonitor.onTrigger = { [weak self] in
            guard let key = self?.pendingHalos.current?.key else { return }
            self?.snoozeHalo(key: key)
        }
        haloController.onDismiss = { [weak self] key in
            self?.endSnooze(key: key)
            self?.clearHalos { $0.key == key }
        }
        haloController.onSnooze = { [weak self] key in
            self?.snoozeHalo(key: key)
        }
        haloController.onGo = { [weak self] key in
            guard let self,
                  let halo = self.pendingHalos.halos.first(where: { $0.key == key })
            else { return }
            HaloJump.go(to: halo)
            self.endSnooze(key: key)
            self.clearHalos { $0.key == key }
        }
        applyDismissShortcut()
        let snoozeRegistered = snoozeShortcutMonitor.update(shortcut: .snooze)
        logger.log("snooze shortcut ⌥Escape; registered \(snoozeRegistered, privacy: .public)")
        eventMonitor.start()
        interactionMonitor.requestPermission()
        enableLoginIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        eventMonitor.stop()
        interactionMonitor.stop()
        shortcutMonitor.stop()
        snoozeShortcutMonitor.stop()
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

    @objc private func selectDismissShortcut(_ sender: NSMenuItem) {
        preferences.dismissShortcut = sender.representedObject as? HaloShortcut
        applyDismissShortcut()
        updateShortcutMenu()
    }

    private func applyDismissShortcut() {
        let shortcut = preferences.dismissShortcut
        let registered = shortcutMonitor.update(shortcut: shortcut)
        logger.log(
            "dismiss shortcut \(shortcut?.title ?? "off", privacy: .public); registered \(registered, privacy: .public)"
        )
        guard !registered else { return }
        statusItem.button?.toolTip =
            "Another application holds \(shortcut?.title ?? "") — pick a different shortcut"
    }

    /// Next snooze length for the key: 2, 4, 8, then 10 minutes on each later press.
    private func nextSnoozeMinutes(key: String) -> Int {
        Self.snoozeMinutes[min(snoozeCounts[key, default: 0], Self.snoozeMinutes.count - 1)]
    }

    /// Hides the halo and shows it again after the next snooze length.
    /// A new show cancels the timer; Go, Dismiss, or a dismiss event also resets the length.
    private func snoozeHalo(key: String) {
        guard let halo = pendingHalos.halos.first(where: { $0.key == key }) else { return }
        let minutes = nextSnoozeMinutes(key: key)
        snoozeCounts[key, default: 0] += 1
        clearHalos { $0.key == key }
        cancelSnooze(key: key)
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.snoozeWorkItems[key] = nil
                self?.showHalo(
                    for: halo.bundleIdentifier, source: halo.source, label: halo.label, kind: halo.kind,
                    color: halo.color
                )
            }
        }
        snoozeWorkItems[key] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(minutes * 60), execute: item)
    }

    private func cancelSnooze(key: String) {
        snoozeWorkItems.removeValue(forKey: key)?.cancel()
    }

    private func endSnooze(key: String) {
        cancelSnooze(key: key)
        snoozeCounts[key] = nil
    }

    private func dismissCurrentHalo() {
        guard let key = pendingHalos.current?.key else { return }
        endSnooze(key: key)
        clearHalos { $0.key == key }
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

    @objc private func selectApplicationColor(_ sender: NSMenuItem) {
        guard let bundleIdentifier = sender.identifier?.rawValue,
              let color = sender.representedObject as? NSColor else { return }
        setApplicationColor(color, bundleIdentifier: bundleIdentifier)
    }

    @objc private func enterApplicationHexColor(_ sender: NSMenuItem) {
        guard let bundleIdentifier = sender.identifier?.rawValue else { return }
        DispatchQueue.main.async {
            self.showHexInput(bundleIdentifier: bundleIdentifier)
        }
    }

    private func showHexInput(bundleIdentifier: String) {
        let input = NSTextField(string: "")
        input.placeholderString = "#7C3AED"
        input.frame.size.width = 220
        let alert = NSAlert()
        alert.messageText = "Enter Hex Color"
        alert.informativeText = "Use six hexadecimal digits."
        alert.accessoryView = input
        alert.addButton(withTitle: "Set Color")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            guard let color = color(fromHex: input.stringValue) else {
                alert.informativeText = "Enter a value like #7C3AED."
                continue
            }
            setApplicationColor(color, bundleIdentifier: bundleIdentifier)
            return
        }
    }

    private func color(fromHex input: String) -> NSColor? {
        let hex = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
        return NSColor(
            calibratedRed: CGFloat((value >> 16) & 0xff) / 255,
            green: CGFloat((value >> 8) & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255,
            alpha: 1
        )
    }

    private func setApplicationColor(_ color: NSColor, bundleIdentifier: String) {
        preferences.applications = preferences.applications.map {
            $0.bundleIdentifier == bundleIdentifier ? $0.withColor(color) : $0
        }
        if pendingHalos.current?.bundleIdentifier == bundleIdentifier {
            showCurrentApplication()
        }
        rebuildApplicationMenu()
    }

    /// Muted halos still show their cards, without sound, so no work is lost.
    @objc private func toggleMute(_ sender: NSMenuItem) {
        guard let bundleIdentifier = sender.representedObject as? String else { return }
        let muted = mutedUntil[bundleIdentifier].map { $0 > Date() } ?? false
        mutedUntil[bundleIdentifier] = muted ? nil : Date().addingTimeInterval(3600)
        rebuildApplicationMenu()
    }

    @objc private func removeApplication(_ sender: NSMenuItem) {
        guard let bundleIdentifier = sender.representedObject as? String else { return }
        clearHalos { $0.bundleIdentifier == bundleIdentifier }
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

    private func showHalo(
        for requestedBundleIdentifier: String?,
        source: String? = nil,
        label: String? = nil,
        kind: HaloEventKind = .completed,
        color: String? = nil
    ) {
        guard preferences.enabled,
              let bundleIdentifier = requestedBundleIdentifier
                ?? preferences.applications.first?.bundleIdentifier,
              preferences.application(bundleIdentifier: bundleIdentifier) != nil
        else {
            return
        }
        let halo = PendingHalo(
            bundleIdentifier: bundleIdentifier, source: source, label: label, kind: kind, color: color
        )
        deferredHalos[halo.key] = nil
        var activity = activity(for: bundleIdentifier)
        // The hook already checks the focused tmux pane; the app being frontmost says nothing about it.
        if source != nil { activity.targetFrontmost = false }
        switch HaloAttention.decide(kind, activity) {
        case .drop:
            logger.debug("drop \(kind.rawValue, privacy: .public) \(halo.key, privacy: .public)")
        case .deferred:
            deferredHalos[halo.key] = halo
            scheduleDeferredCheck()
        case let .show(sound):
            present(halo, sound: sound)
        }
    }

    private func activity(for bundleIdentifier: String) -> HaloActivity {
        var activity = HaloActivityProbe.activity(target: bundleIdentifier)
        activity.muted = mutedUntil[bundleIdentifier].map { $0 > Date() } ?? false
        activity.secondsSinceCompletionSound = Date().timeIntervalSince(lastCompletionSound)
        return activity
    }

    /// Offers each deferred halo to the policy again every three seconds.
    private func scheduleDeferredCheck() {
        guard deferredWorkItem == nil, !deferredHalos.isEmpty else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.deferredWorkItem = nil
                for halo in self.deferredHalos.values {
                    self.showHalo(
                        for: halo.bundleIdentifier, source: halo.source, label: halo.label, kind: halo.kind,
                    color: halo.color
                    )
                }
                self.scheduleDeferredCheck()
            }
        }
        deferredWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }

    private func present(_ halo: PendingHalo, sound: Bool) {
        let bundleIdentifier = halo.bundleIdentifier
        cancelSnooze(key: halo.key)
        // A duplicate of a pending halo makes no new interruption.
        guard pendingHalos.add(halo) else { return }
        if sound {
            // Glass is the sound the old terminal-notifier hooks used.
            NSSound(named: "Glass")?.play()
            if !halo.kind.isUrgent { lastCompletionSound = Date() }
        }
        scheduleReminder(for: halo)
        logger.debug("show \(halo.key, privacy: .public); pending \(self.pendingKeys, privacy: .public)")
        if !interactionMonitor.isApplicationRunning(bundleIdentifier) {
            notRunningWorkItems[bundleIdentifier]?.cancel()
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.clearHalos { $0.bundleIdentifier == bundleIdentifier }
                }
            }
            notRunningWorkItems[bundleIdentifier] = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: item)
        }
        refreshInteractionMonitor()
        showCurrentApplication()
    }

    /// Replays the sound for an urgent halo every five minutes while it waits.
    private func scheduleReminder(for halo: PendingHalo) {
        reminderWorkItems.removeValue(forKey: halo.key)?.cancel()
        guard halo.kind.isUrgent else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self,
                      let pending = self.pendingHalos.halos.first(where: { $0.key == halo.key }),
                      pending.kind.isUrgent
                else { return }
                let activity = self.activity(for: pending.bundleIdentifier)
                if HaloAttention.decide(pending.kind, activity) == .show(sound: true) {
                    NSSound(named: "Glass")?.play()
                }
                self.scheduleReminder(for: pending)
            }
        }
        reminderWorkItems[halo.key] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + HaloAttention.blockerReminder, execute: item)
    }

    private var pendingKeys: String {
        pendingHalos.halos.map(\.key).joined(separator: ",")
    }

    private func clearHalos(where shouldClear: (PendingHalo) -> Bool) {
        guard pendingHalos.removeAll(where: shouldClear) else { return }
        logger.debug("clear; pending \(self.pendingKeys, privacy: .public)")
        let pendingKeys = Set(pendingHalos.halos.map(\.key))
        for key in reminderWorkItems.keys where !pendingKeys.contains(key) {
            reminderWorkItems.removeValue(forKey: key)?.cancel()
        }
        let pendingApplications = Set(pendingHalos.halos.map(\.bundleIdentifier))
        for (bundleIdentifier, item) in notRunningWorkItems
        where !pendingApplications.contains(bundleIdentifier) {
            item.cancel()
            notRunningWorkItems[bundleIdentifier] = nil
        }
        refreshInteractionMonitor()
        if pendingHalos.isEmpty {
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
        snoozeWorkItems.values.forEach { $0.cancel() }
        snoozeWorkItems = [:]
        snoozeCounts = [:]
        reminderWorkItems.values.forEach { $0.cancel() }
        reminderWorkItems = [:]
        deferredWorkItem?.cancel()
        deferredWorkItem = nil
        deferredHalos = [:]
        pendingHalos = PendingHalos()
        interactionMonitor.stop()
        haloController.hideHalo()
    }

    private func showCurrentApplication() {
        guard let halo = pendingHalos.current,
              let application = preferences.application(
                bundleIdentifier: halo.bundleIdentifier
              )
        else {
            return
        }
        haloController.showHalo(
            duration: preferences.duration,
            color: halo.color.flatMap(color(fromHex:)) ?? application.color
        )
        haloController.showCards(
            pendingHalos.halos.compactMap { pending in
                preferences.application(bundleIdentifier: pending.bundleIdentifier).map {
                    HaloCard(
                        key: pending.key,
                        label: pending.kind.mark + " " + (pending.label ?? $0.name),
                        color: pending.color.flatMap(color(fromHex:)) ?? $0.color,
                        snoozeMinutes: nextSnoozeMinutes(key: pending.key)
                    )
                }
            },
            currentKey: halo.key
        )
        cycleWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.pendingHalos.isEmpty else { return }
                self.pendingHalos.advance()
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
        // Only halos without a source clear on application interaction.
        let running = Set(pendingHalos.halos.filter {
            $0.source == nil && interactionMonitor.isApplicationRunning($0.bundleIdentifier)
        }.map(\.bundleIdentifier))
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

        let shortcutMenu = NSMenu()
        let shortcutChoices: [HaloShortcut?] = [nil] + HaloShortcut.presets
        shortcutItems = shortcutChoices.map { shortcut in
            let item = shortcutMenu.addItem(
                withTitle: shortcut?.title ?? "Off",
                action: #selector(selectDismissShortcut(_:)),
                keyEquivalent: ""
            )
            if let shortcut { item.representedObject = shortcut }
            return item
        }
        let shortcutItem = NSMenuItem(
            title: "Dismiss Shortcut",
            action: nil,
            keyEquivalent: ""
        )
        shortcutItem.submenu = shortcutMenu
        settingsMenu.addItem(shortcutItem)
        updateShortcutMenu()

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

    private func updateShortcutMenu() {
        shortcutItems.forEach {
            let shortcut = $0.representedObject as? HaloShortcut
            $0.state = shortcut == preferences.dismissShortcut ? .on : .off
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
            let colorMenu = NSMenu()
            for (index, title) in ["Green", "Orange", "Blue", "Purple", "Yellow"].enumerated() {
                let components = nextColorComponents(index)
                let color = NSColor(
                    calibratedRed: components[0],
                    green: components[1],
                    blue: components[2],
                    alpha: components[3]
                )
                let colorItem = colorMenu.addItem(
                    withTitle: title,
                    action: #selector(selectApplicationColor(_:)),
                    keyEquivalent: ""
                )
                colorItem.identifier = NSUserInterfaceItemIdentifier(application.bundleIdentifier)
                colorItem.representedObject = color
                colorItem.state = application.color == color ? .on : .off
            }
            colorMenu.addItem(.separator())
            let hexItem = colorMenu.addItem(
                withTitle: "Enter Hex…",
                action: #selector(enterApplicationHexColor(_:)),
                keyEquivalent: ""
            )
            hexItem.identifier = NSUserInterfaceItemIdentifier(application.bundleIdentifier)
            let colorItem = NSMenuItem(title: "Choose Color", action: nil, keyEquivalent: "")
            colorItem.submenu = colorMenu
            submenu.addItem(colorItem)
            let muted = mutedUntil[application.bundleIdentifier].map { $0 > Date() } ?? false
            let muteItem = submenu.addItem(
                withTitle: muted ? "Unmute" : "Mute for 1 Hour",
                action: #selector(toggleMute(_:)),
                keyEquivalent: ""
            )
            muteItem.representedObject = application.bundleIdentifier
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
