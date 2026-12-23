// The card page (web/Desk.tsx) on the right edge of every desktop of the chosen monitors, above every app.
import AppKit
import StarscreamCore
import WebKit

/// A click works at once, although the panel never becomes key and another app is in front.
final class CardWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Whether fingers lie on the trackpad. A wheel event in the page does not say, and a heading opens only after they lift (Sutragana's readingLine.ts).
    /// A mouse wheel and the momentum after a lift have no phase.
    private var fingersDown = false

    override func scrollWheel(with event: NSEvent) {
        let down = !event.phase.isEmpty && event.phase.isDisjoint(with: [.ended, .cancelled])
        if down != fingersDown {
            fingersDown = down
            evaluateJavaScript("window.dispatchEvent(new CustomEvent('trackpad:fingers', { detail: \(down) }))")
        }
        super.scrollWheel(with: event)
    }
}

/// A borderless panel refuses the keyboard. This one takes it when the user clicks a field, and the app in front stays in front.
final class CardWindow: NSPanel {
    override var canBecomeKey: Bool { true }

    /// AppKit dulls Liquid Glass (no lens, no colour) in a window that is not in front, and this panel almost never is.
    /// The name is private to AppKit. If it changes, the glass only looks dull again.
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
}

/// One panel on each chosen monitor.
@MainActor
final class Panels {
    static let shared = Panels()
    private var panels: [String: CardPanel] = [:]

    func show() {
        // A move goes to another app, or to a panel while it takes the mouse (CardPanel).
        NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in MainActor.assumeIsolated { self?.follow() } }
        NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in MainActor.assumeIsolated { self?.follow() }; return event }
        // A dragged file sends no plain moves. Only an open card follows it, so a drag of a scrollbar at the edge opens no card.
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            MainActor.assumeIsolated { self?.panels.values.filter(\.cardOpen).forEach { $0.follow() } }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                Panels.shared.place()
                Preferences.shared.refresh()
            }
        }
        started = true
        place()
    }

    private var started = false
    private func follow() { panels.values.forEach { $0.follow() } }
    func tellLook() { panels.values.forEach { $0.tellLook() } }
    func tellHeight() { panels.values.forEach { $0.tellHeight() } }
    func refrost() { panels.values.forEach { $0.refrost() } }

    /// When the settings window opened, or nil. Until it closes, the page shows test cards of every kind (web/samples.ts).
    private(set) var testing: String?
    private var watch: Timer?

    func test(_ on: Bool) {
        guard on != (testing != nil) else { return }
        testing = on ? String(Int(Date().timeIntervalSince1970)) : nil
        panels.values.forEach { $0.tellTests() }
        watch?.invalidate()
        // Our own app is in front now, and macOS then sends pointer moves only to its own windows.
        watch = on ? Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in MainActor.assumeIsolated { Panels.shared.follow() } } : nil
    }

    static var monitors: [(id: String, screen: NSScreen)] {
        NSScreen.screens.compactMap { screen in screen.monitorID.map { ($0, screen) } }
    }

    /// The connected monitors that show the cards. With every chosen monitor unplugged, the menu bar monitor shows them.
    nonisolated static func shown(_ chosen: [String]?, connected: [String]) -> [String] {
        guard let chosen else { return connected }
        let shown = connected.filter(chosen.contains)
        return shown.isEmpty ? Array(connected.prefix(1)) : shown
    }

    /// The choice after a click on one monitor. The last connected one stays on, and an unplugged one keeps its place.
    nonisolated static func toggled(_ id: String, _ chosen: [String]?, connected: [String]) -> [String]? {
        let now = chosen ?? connected
        guard now.contains(id) else { return now + [id] }
        let left = now.filter { $0 != id }
        return left.contains(where: connected.contains) ? left : chosen
    }

    func place() {
        guard started else { return }
        let monitors = Self.monitors, ids = Self.shown(Preferences.shared.chosen, connected: monitors.map(\.id))
        for (id, panel) in panels where !ids.contains(id) {
            panel.remove()
            panels[id] = nil
        }
        for (id, screen) in monitors where ids.contains(id) {
            let panel = panels[id] ?? CardPanel(monitor: id)
            panel.place(on: screen)
            if panels.updateValue(panel, forKey: id) == nil { panel.load() }
        }
    }
}

private extension NSScreen {
    /// The same after a restart or a replug; the display number is not.
    var monitorID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }
}

/// The cards on one monitor.
@MainActor
final class CardPanel: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    /// Room for a card that the user made wide, and its glow. A smaller monitor gives all it has.
    static let width: CGFloat = 1000
    /// The strip at the screen edge where the pointer reaches a closed card (web/desk.ts, PEEK and cardAt).
    nonisolated static let edge: CGFloat = 90

    private let panel = CardWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let web: CardWebView
    private let glass = GlassHost()
    /// The page keeps one card size per monitor.
    private let monitor: String
    /// The open card in page points, or nil. Only there does the panel take the mouse.
    private var hot: CGRect?
    var cardOpen: Bool { hot != nil }
    private var pointerInside = false

    init(monitor: String) {
        self.monitor = monitor
        let configuration = WKWebViewConfiguration()
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
        // Only the page itself gets the secret (web/token.ts). A page that a model wrote runs in a frame.
        configuration.userContentController.addUserScript(WKUserScript(
            source: "window.starscreamToken = '\(desk.token)'", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = CardWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(self, name: "desk")
        web.setValue(false, forKey: "drawsBackground")
        web.isInspectable = true
        web.navigationDelegate = self
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        let content = NSView()
        web.autoresizingMask = [.width, .height]
        glass.autoresizingMask = [.width, .height]
        content.addSubview(glass)
        content.addSubview(web)
        panel.contentView = content
        web.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    func load() {
        var parts = URLComponents(url: desk.address, resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "monitor", value: monitor), URLQueryItem(name: "look", value: Preferences.shared.look.rawValue),
                            URLQueryItem(name: "height", value: String(Preferences.shared.closedHeight))]
        web.load(URLRequest(url: parts.url!, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    func place(on screen: NSScreen) {
        let area = screen.visibleFrame, width = min(Self.width, area.width)
        panel.setFrame(NSRect(x: area.maxX - width, y: area.minY, width: width, height: area.height), display: true)
        panel.orderFrontRegardless()
    }

    /// The page's controller holds this object, so it must let go for the page to end.
    func remove() {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "desk")
        web.stopLoading()
        panel.contentView = nil
        panel.close()
    }

    // MARK: Pointer

    @objc func mouseMoved(with event: NSEvent) { follow() }
    @objc func mouseEntered(with event: NSEvent) { follow() }
    @objc func mouseExited(with event: NSEvent) { follow() }

    /// The pointer in page points (origin top left) when the cards need it: at the edge, or anywhere on the panel while a card is open.
    nonisolated static func pagePoint(_ mouse: NSPoint, in frame: NSRect, cardOpen: Bool) -> CGPoint? {
        // The last pixel column reports maxX, which NSRect.contains leaves out.
        guard mouse.x >= (cardOpen ? frame.minX : frame.maxX - edge), mouse.x <= frame.maxX,
              mouse.y >= frame.minY, mouse.y <= frame.maxY else { return nil }
        return CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
    }

    func follow() {
        let point = Self.pagePoint(NSEvent.mouseLocation, in: panel.frame, cardOpen: hot != nil)
        let takes = point.map { hot?.contains($0) == true } ?? false
        // A resize may take the pointer off the card, and the panel keeps the mouse until the button is up.
        if panel.ignoresMouseEvents == takes, takes || NSEvent.pressedMouseButtons == 0 { panel.ignoresMouseEvents = !takes }
        guard point != nil || pointerInside else { return }
        pointerInside = point != nil
        tell("pointer", point.map { ["x": $0.x, "y": $0.y] })
    }

    /// Hands the keyboard back when the card closes. Only an ordered-out panel gives it to the window that had it.
    private func releaseKeys() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    // MARK: Page

    func tellLook() { tell("look", Preferences.shared.look.rawValue) }
    func tellHeight() { tell("height", Preferences.shared.closedHeight) }
    /// The page slides a card out to show the frost.
    func refrost() {
        glass.refrost()
        tell("frost", Preferences.shared.frost)
    }
    func tellTests() { tell("tests", Panels.shared.testing) }

    private static func rect(_ box: Any?) -> CGRect? {
        (box as? [String: Double]).map { CGRect(x: $0["x"] ?? 0, y: $0["y"] ?? 0, width: $0["w"] ?? 0, height: $0["h"] ?? 0) }
    }

    private func tell(_ name: String, _ detail: Any?) {
        let json = String(decoding: JSON.data(detail ?? NSNull()), as: UTF8.self)
        web.evaluateJavaScript("window.dispatchEvent(new CustomEvent('starscream:\(name)', { detail: \(json) }))")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        switch body["type"] as? String {
        case "ready":
            tellLook()
            tellHeight()
            if Panels.shared.testing != nil { tellTests() }
        case "type":
            panel.makeKey()
            panel.makeFirstResponder(web)
        case "hot":
            hot = Self.rect(body["box"])
            follow()
            if hot == nil { releaseKeys() }
        case "glass": glass.show((body["panes"] as? [Any] ?? []).compactMap(Pane.init))
        case "copy":
            guard let text = body["text"] as? String, !text.isEmpty else { break }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        default: break
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hot = nil
        glass.show([])
    }

    /// WebKit ends the page's process when memory runs out, and the cards would stay away until a restart.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

    /// The panel keeps its own page. A web link that the user clicks in an answer opens outside. A frame shows its own page and opens nothing.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let clicked = action.navigationType == .linkActivated, scheme = url.scheme?.lowercased() ?? ""
        if !clicked {
            let own = url.host == desk.address.host && url.port == desk.address.port
            return decisionHandler(action.targetFrame?.isMainFrame ?? true ? (own ? .allow : .cancel) : .allow)
        }
        // WebKit can leave sourceFrame nil although its Swift type is not optional.
        let fromPage = (action.value(forKey: "sourceFrame") as? WKFrameInfo)?.isMainFrame == true
        if fromPage, ["http", "https", "mailto", "sutragana"].contains(scheme) { NSWorkspace.shared.open(url) }
        decisionHandler(.cancel)
    }
}
