import CryptoKit
import Darwin
import Foundation

/// The desk: one card for each session that finished a reply or waits for the user, and the actions of those cards.
/// Every method can block its thread, and each request has its own (Server).
public final class Desk {
    public static let port = UInt16(ProcessInfo.processInfo.environment["STARSCREAM_PORT"] ?? "") ?? 19422
    /// The secret that a page needs before it may read cards or act. Only our own panels get it, so another page or program on this Mac cannot approve a command.
    public let token: String

    private static let kept = 20  // sessions, newest first
    /// Seconds that a hook may wait. Codex shows its own prompt only after the hook lets go; Claude Code shows it at the same time.
    private static let hold: [String: TimeInterval] = ["claude-code": 86_400, "codex": 600]

    private let folder: URL, web: URL, home: URL, port: UInt16
    private let files: SessionFiles
    var terminals = Terminals(), sutragana = Sutragana()
    private let server = Server()
    private let lock = NSLock()
    private var events: [Event] = []
    private var asks: [Waiting] = []
    /// Sutragana's last cards, by event. They stay on the desk while it restarts, and all monitors share one request.
    private var canvasCards: [String: Row] = [:], canvasEvents: [Event] = [], canvasRead = Date.distantPast

    /// `folder` keeps the events and pasted pictures. `web` holds the built card page.
    public init(folder: URL, web: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                env: [String: String] = ProcessInfo.processInfo.environment, port: UInt16 = Desk.port) {
        (self.folder, self.web, self.home, self.port) = (folder, web, home, port)
        files = SessionFiles(home: home, env: env)
        token = env["STARSCREAM_TOKEN"] ?? SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).map { String(format: "%02x", $0) }.joined() }
        if let data = try? Data(contentsOf: folder.appendingPathComponent("desk.json")), let rows = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            events = rows.compactMap { ($0 as? Row).flatMap(Event.init) }
        }
    }

    /// The address of the card page.
    public var address: URL { URL(string: "http://127.0.0.1:\(port)/")! }

    /// Throws a text for the user when the port is taken.
    public func start() throws {
        do { try server.start(port: port) { [self] in answer($0) } } catch let refusal as Refusal {
            throw NSError(domain: "Starscream", code: 1, userInfo: [NSLocalizedDescriptionKey: refusal.text])
        }
    }

    private func locked<T>(_ work: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try work()
    }

    // MARK: Events

    /// Keeps the newest event of each session.
    func remember(_ event: Event) {
        var event = event
        event.at = String(format: "%.6f", Date().timeIntervalSince1970)
        locked {
            events = Array(([event] + events.filter { ($0.tool, $0.session) != (event.tool, event.session) }).prefix(Self.kept))
            save()
        }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? JSON.data(events.map(\.row)).write(to: folder.appendingPathComponent("desk.json"), options: .atomic)
    }

    /// Takes one reply off the desk. `at` names the reply, so a newer one of the same session stays.
    private func dismiss(_ tool: String, _ session: String, _ at: String) {
        locked {
            let left = events.filter { ($0.tool, $0.session, $0.at) != (Cards.hookTool(tool), session, at) }
            guard left.count < events.count else { return }
            events = left
            save()
        }
    }

    // MARK: Cards

    /// The open asks, then the replies, newest first.
    func cards() -> [Row] {
        let (events, asks) = locked { (self.events, self.asks) }
        readCanvases(events.filter { $0.tool == "sutragana" })
        return asks.compactMap(askCard) + events.compactMap(card)
    }

    private func card(_ event: Event) -> Row? {
        let shown = event.tool == "sutragana" ? locked { canvasCards[key(event)] } : sessionCard(event)
        return shown.map { $0.merging(["session": event.session, "turn": event.turn, "at": event.at]) { $1 } }
    }

    private func key(_ event: Event) -> String { "\(event.session)@\(event.at)" }

    private func readCanvases(_ events: [Event]) {
        guard !events.isEmpty, locked({ events != canvasEvents || Date().timeIntervalSince(canvasRead) > 2 }) else { return }
        var read: [String: Row] = [:], answered = Set<String>()
        let colours = colours
        for (_, group) in Dictionary(grouping: events, by: { Sutragana.base($0.url) }) {
            guard let cards = sutragana.cards(group) else { continue }
            for (event, card) in zip(group, cards) {
                answered.insert(key(event))
                read[key(event)] = card.map {
                    $0.merging(["tool": "sutragana", "can": ["open", "reply"], "colour": colours.colour($0.text("provider"), $0.text("model"))]) { $1 }
                }
            }
        }
        locked {
            let live = Set(events.map(key))
            canvasCards = canvasCards.filter { live.contains($0.key) && !answered.contains($0.key) }.merging(read) { $1 }
            (canvasEvents, canvasRead) = (events, Date())
        }
    }

    /// Sutragana's model colours, so a model has one colour in both apps.
    private var colours: ModelColours { ModelColours(file: home.appendingPathComponent(".sutragana/model-colours.json")) }

    /// What every card of an outside session shows. Nil for a headless run.
    private func outside(_ event: Event, _ found: Found) -> Row? {
        guard let app = found.entrypoint.flatMap({ Cards.apps[$0] }) else { return nil }
        let codex = event.tool == "codex", model = found.model ?? ""
        return ["tool": app, "title": found.title, "question": found.question, "answer": found.answer ?? "", "model": found.model ?? NSNull(),
                "project": URL(fileURLWithPath: event.project).lastPathComponent, "can": Cards.abilities(app, event.place),
                "colour": colours.colour(codex ? "codex" : "claude", codex ? model : ModelColours.alias(model))]
    }

    /// Nil once the session goes on: the user is back in it, or the reply is not saved yet.
    private func sessionCard(_ event: Event) -> Row? {
        let found = event.tool == "codex" ? files.found("codex", event.session, "codex", Sessions.codex)
            : files.found("claude-code", event.session, "reply", Sessions.lastReply)
        guard let found, let answer = found.answer, var card = outside(event, found) else { return nil }
        card["event"] = Cards.kind(answer, failed: found.failed)
        return card
    }

    // MARK: Asks

    /// One open ask: the hook's thread waits on `decided`.
    final class Waiting {
        let ask: Ask, id = UUID().uuidString, since = Date(), decided = DispatchSemaphore(value: 0)
        var decision: Decision?
        var checked: Date?  // The save of the session file that `settled` read last.
        init(_ ask: Ask) { self.ask = ask }
    }

    /// Nil when no user sits at the session.
    private func askCard(_ waiting: Waiting) -> Row? {
        let ask = waiting.ask, event = ask.event
        let found = event.tool == "codex" ? files.found("codex", event.session, "codex", Sessions.codex)
            : files.found("claude-code", event.session, "facts", Sessions.facts)
        guard var found else { return nil }
        found.answer = nil
        guard var card = outside(event, found) else { return nil }
        card["event"] = "input_needed"
        card["can"] = Cards.abilities(card.text("tool"), event.place).filter { $0 == "open" }  // A reply typed now would land in the open prompt.
        card["ask"] = ["id": waiting.id].merging(ask.isQuestion ? ["questions": ask.input.rows("questions")]
            : ["name": ask.name, "text": Cards.request(ask.name, ask.input)] as Row) { $1 }
        return card.merging(["session": event.session, "turn": "", "at": String(format: "%.6f", waiting.since.timeIntervalSince1970)]) { $1 }
    }

    /// Whether the ask ended without us: its agent quit, or the user answered in the terminal.
    /// Claude Code shows its own prompt beside the hook, and it does not tell the hook which one won.
    private func settled(_ waiting: Waiting) -> Bool {
        let ask = waiting.ask
        if ask.pid > 0, kill(ask.pid, 0) != 0, errno == ESRCH { return true }
        guard ask.event.tool != "codex", var url = files.file("claude-code", ask.event.session) else { return false }
        if !ask.agent.isEmpty {
            let agent = ask.agent.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "", options: .regularExpression)
            url = url.deletingPathExtension().appendingPathComponent("subagents/agent-\(agent).jsonl")
        }
        guard let saved = SessionFiles.saved(url), saved >= waiting.since, saved != waiting.checked, let data = try? Data(contentsOf: url) else { return false }
        waiting.checked = saved
        return Sessions.settled(Sessions.entries(data), tool: ask.name, input: ask.input, since: waiting.since)
    }

    /// Holds the hook of a tool call until the user decides. Nil is no opinion: the tool then asks in its own window.
    func ask(_ ask: Ask, gone: () -> Bool) -> Row? {
        let waiting = Waiting(ask)
        guard askCard(waiting) != nil else { return nil }
        locked { asks.append(waiting) }
        while Date().timeIntervalSince(waiting.since) < Self.hold[ask.event.tool]! {
            if waiting.decided.wait(timeout: .now() + 1) == .success || gone() || settled(waiting) { break }
        }
        let made = locked { asks.removeAll { $0 === waiting }; return waiting.decision }
        return made.flatMap { $0.choice == "elsewhere" ? nil : $0.output(for: ask) }
    }

    /// One decision for one ask. An ask that already ended refuses, so a late click approves nothing.
    func decide(_ id: String, _ made: Decision) throws {
        try locked {
            guard let waiting = asks.first(where: { $0.id == id }), waiting.decision == nil else { throw Refusal("This was already answered") }
            guard made.choice != "allow" || waiting.ask.isQuestion == (made.answers != nil) else {
                throw Refusal("A question needs answers, and only a question takes them", 400)
            }
            waiting.decision = made
            waiting.decided.signal()
        }
    }

    // MARK: Actions

    /// The event behind a card, also while its session waits.
    private func event(_ body: Row) throws -> Event {
        let tool = Cards.hookTool(body.text("tool")), session = body.text("session")
        let all = locked { asks.map(\.ask.event) + events }
        guard let event = all.first(where: { $0.tool == tool && $0.session == session }) else { throw Refusal("This card is gone") }
        return event
    }

    /// Where the session's terminal is. A Codex hook does not know, so its pane is found by what it shows.
    private func place(_ event: Event, exact: Bool) throws -> String {
        guard event.tool == "codex" else { return event.place }
        guard let found = files.found("codex", event.session, "codex", Sessions.codex) else { throw Refusal("Codex has no file of this session") }
        return try terminals.findCodex(folder: event.project, words: found.answer ?? found.question, exact: exact)
    }

    /// Claude desktop has its own id for each session, and its record names the CLI session.
    private func claudeDesktopLink(_ session: String) throws -> String {
        let records = SessionFiles.children(home.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions"))
            .flatMap(SessionFiles.children).flatMap(SessionFiles.children)
            .filter { $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json" }
        guard let record = records.first(where: { (try? Data(contentsOf: $0)).flatMap(JSON.row)?.text("cliSessionId") == session }) else {
            throw Refusal("Claude desktop has no record of this session")
        }
        return "claude://code/continue?session=\(record.deletingPathExtension().lastPathComponent)&source=desktop_action"
    }

    /// Brings the session's own window forward. With `text`, Codex desktop gets it as a draft.
    func open(_ body: Row) throws {
        let event = try event(body), text = Terminals.clean(body.text("text"))
        switch body.text("tool") {
        case "sutragana": try terminals.open(Sutragana.link(event))
        case "claude-desktop": try terminals.open(claudeDesktopLink(event.session))
        case "codex-desktop":
            let safe = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            try terminals.open("codex://threads/\(event.session)" + (safe.isEmpty ? "" : "?prompt=\(safe)"))
        default: try terminals.show(place(event, exact: false))
        }
    }

    /// Hands the reply to the card's session. A terminal reply then waits until the session file shows that the session went on.
    func reply(_ body: Row) throws {
        let event = try event(body), text = Terminals.clean(body.text("text"))
        guard !text.isEmpty else { throw Refusal("The reply is empty", 400) }
        guard event.at == body.text("at"), let card = card(event) else { throw Refusal("The session went on since this card. Open it to reply") }
        if event.tool == "sutragana" { return try sutragana.reply(event, card: card, text: text, branch: body.flag("branch")) }
        try terminals.reply(at: place(event, exact: true), tool: event.tool, text: text)
        for _ in 0..<20 {
            if sessionCard(event) == nil { return }
            terminals.pause(0.25)
        }
        throw Refusal("The reply is in the terminal, but the session has not taken it. Open it to check")
    }

    // MARK: Pictures

    private static let pictures = ["image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp"]
    /// The project the page names for a card that is not Sutragana's.
    private static let ownProject = "starscream"

    /// A pasted picture is a file, so the agent reads it by path. One for a canvas goes to its project, because the canvas shows it too.
    private func picture(_ request: Request) throws -> Response {
        let project = request.headers["x-sutragana-project"] ?? request.query["project"] ?? Self.ownProject
        guard project == Self.ownProject else {
            guard let answer = sutragana.forward(request, project: project) else { throw Refusal("Sutragana is not running") }
            return answer
        }
        let folder = folder.appendingPathComponent("images")
        if request.method == "GET" {
            let name = request.path.components(separatedBy: "/").last ?? "", type = Self.pictures.first { $0.value == (name as NSString).pathExtension }?.key
            guard let type, name.matches(#"\A[0-9a-f]{16}\.[a-z]+\z"#), let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { throw Refusal("No such picture", 404) }
            return Response(type: type, body: data, keep: true)
        }
        guard let kind = Self.pictures[request.headers["content-type"] ?? ""], !request.body.isEmpty else { throw Refusal("Paste a PNG, JPEG, GIF or WebP picture", 400) }
        let name = SHA256.hash(data: request.body).prefix(8).map { String(format: "%02x", $0) }.joined()
        let url = folder.appendingPathComponent("\(name).\(kind)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try request.body.write(to: url, options: .atomic)
        } catch { throw Refusal("The picture could not be saved") }
        return .json(["path": url.path])
    }

    // MARK: Todos

    /// A box or its status menu on a canvas card. Sutragana keeps the todo and runs its tick hooks, which can take a while.
    private func todo(_ request: Request) throws -> Response {
        let canvas = request.path.components(separatedBy: "/")[2]
        let url = locked { events.first { $0.tool == "sutragana" && $0.session == canvas }?.url } ?? ""
        guard let answer = sutragana.forward(request, project: request.headers["x-sutragana-project"] ?? "library", url: url, timeout: 60) else {
            throw Refusal("Sutragana is not running. Open it to change a todo")
        }
        if request.method == "POST" { locked { canvasRead = .distantPast } }  // The next read shows the new box.
        return answer
    }

    // MARK: Routes

    func answer(_ request: Request) -> Response {
        // A page of another site can reach 127.0.0.1 through its own name (DNS rebinding) or by a form.
        let own = ["127.0.0.1:\(port)", "localhost:\(port)"]
        guard own.contains(request.headers["host"] ?? ""), request.headers["origin"].map({ own.map { "http://\($0)" }.contains($0) }) ?? true else {
            return .refused(Refusal("Starscream answers only this Mac", 403))
        }
        do { return try route(request) } catch let refusal as Refusal { return .refused(refusal) } catch { return .refused(Refusal("\(error)")) }
    }

    private func route(_ request: Request) throws -> Response {
        let body = JSON.row(request.body) ?? [:]
        switch (request.method, request.path) {
        case ("GET", "/health"): return .json(["app": "starscream", "pid": Int(getpid())])
        // The two routes of the hooks. They put a card on the desk and can do nothing else, so they need no secret.
        case ("POST", "/desk"):
            guard let event = Event(body) else { throw Refusal("An event needs a known tool and a session", 400) }
            remember(event)
            return .ok
        case ("POST", "/desk/ask"):
            guard let asked = Ask(body) else { throw Refusal("An ask needs a tool, a session and a name", 400) }
            return ask(asked, gone: request.gone).map { .json($0) } ?? .none
        default: break
        }
        // A script or a picture tag sends no header. A picture's name is its hash, so only a page that shows it knows it.
        if request.method == "GET", request.path != "/desk", !request.path.hasPrefix("/canvases/") {
            if request.path.hasPrefix("/images/") { return try picture(request) }
            if request.path.hasPrefix("/extensions") { return sutragana.forward(request, project: "library") ?? .json([Row]()) }
            return try page(request.path)
        }
        guard request.headers["x-starscream-token"] == token else { throw Refusal("Only Starscream's own cards may do this", 403) }
        if request.path.matches(#"\A/canvases/[\w-]+/todos/(transitions|done)\z"#) { return try todo(request) }
        switch (request.method, request.path) {
        case ("GET", "/desk"): return .json(cards())
        case ("DELETE", "/desk"): dismiss(request.query["tool"] ?? "", request.query["session"] ?? "", request.query["at"] ?? "")
        case ("POST", "/desk/decide"):
            guard let made = Decision(body) else { throw Refusal("Unknown decision", 400) }
            try decide(body.text("id"), made)
        case ("POST", "/desk/open"): try open(body)
        case ("POST", "/desk/reply"): try reply(body)
        case ("POST", "/images"): return try picture(request)
        case ("POST", "/targets/resolve"), ("POST", "/targets/open"):  // File links in an answer follow Sutragana's link rules.
            let project = request.headers["x-sutragana-project"] ?? "library"
            guard let answer = sutragana.forward(request, project: project == Self.ownProject ? "library" : project) else { throw Refusal("File links open through Sutragana, which is not running") }
            return answer
        default: throw Refusal("Not found", 404)
        }
        return .ok
    }

    private static let types = ["html": "text/html; charset=utf-8", "js": "text/javascript", "css": "text/css", "woff2": "font/woff2", "woff": "font/woff",
                                "ttf": "font/ttf", "svg": "image/svg+xml", "png": "image/png", "wasm": "application/wasm", "json": "application/json"]

    private func page(_ path: String) throws -> Response {
        let name = path == "/" ? "index.html" : String(path.dropFirst())
        guard !name.components(separatedBy: "/").contains(where: { $0.hasPrefix(".") }), let type = Self.types[(name as NSString).pathExtension],
              let data = try? Data(contentsOf: web.appendingPathComponent(name)) else { throw Refusal("Not found", 404) }
        return Response(type: type, body: data, keep: name.hasPrefix("assets/"))
    }
}
