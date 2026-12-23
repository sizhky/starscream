import Foundation

/// Reaches the terminal that runs an agent session: brings it forward, or types a reply at its prompt.
/// A place names where a session runs, as starscream-hook.sh reports it: `tmux:%12`, `rex:block:<id>` or `app:<bundle id>`.
struct Terminals {
    typealias Run = (_ program: String, _ arguments: [String], _ text: String?) throws -> String
    var command: Run = Shell.run
    var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }

    private static let rexApp = "com.superlogical.rex"
    /// Every tmux reply uses one paste buffer, so two at once could swap their texts.
    private static let typing = NSLock()

    @discardableResult
    private func run(_ program: String, _ arguments: String..., text: String? = nil) throws -> String { try command(program, arguments, text) }

    private func rex(_ arguments: String...) throws -> Row { JSON.row(Data(try command("rex", arguments, nil).utf8)) ?? [:] }

    static func split(_ place: String) throws -> (kind: String, target: String) {
        guard place.matches(#"\A(tmux:%\d+|rex:(block:)?[0-9a-f-]{6,64}|app:[A-Za-z0-9.-]{3,120})\z"#), let colon = place.firstIndex(of: ":") else {
            throw Refusal("This session runs in no terminal that Starscream can reach")
        }
        return (String(place[..<colon]), String(place[place.index(after: colon)...]))
    }

    // MARK: Screen

    private static let codes = try! NSRegularExpression(pattern: #"\x1b\[([0-9;:]*)m|\x1b\[(\d*)C|\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)"#)

    /// One screen line as the user typed it: dim text is a placeholder, so it reads as spaces.
    static func typed(_ line: String) -> String {
        let source = line as NSString
        var out = "", dim = false, at = 0
        func add(to end: Int) {
            let piece = source.substring(with: NSRange(location: at, length: end - at))
            out += dim ? String(repeating: " ", count: piece.count) : piece
        }
        for code in codes.matches(in: line, range: NSRange(location: 0, length: source.length)) {
            add(to: code.range.location)
            at = code.range.upperBound
            if code.range(at: 1).location != NSNotFound {
                let style = source.substring(with: code.range(at: 1))
                for part in (style.isEmpty ? "0" : style).components(separatedBy: ";") {
                    dim = part == "2" || (dim && part != "0" && part != "22")
                    if part == "38" || part == "48" { break }  // The rest is a colour, where a 2 means RGB.
                }
            } else if code.range(at: 2).location != NSNotFound {
                out += String(repeating: " ", count: min(1000, Int(source.substring(with: code.range(at: 2))) ?? 1))
            }
        }
        add(to: source.length)
        return out.replacingOccurrences(of: "\u{a0}", with: " ")
    }

    private static func shownLines(_ screen: String) -> [String] {
        screen.lines.map { String(typed($0).drop { $0.isWhitespace }) }
    }

    private static func isPrompt(_ line: String) -> Bool { line.hasPrefix("❯") || line.hasPrefix("›") }

    /// Whether the last prompt line on the screen is empty. A menu line and a half-written draft are not.
    static func promptFree(_ screen: String) -> Bool {
        guard let prompt = shownLines(screen).last(where: isPrompt) else { return false }
        return String(prompt.dropFirst().prefix(4)).trimmed.isEmpty
    }

    /// How many images the prompt on the screen holds. Earlier messages do not count.
    static func imagesAtPrompt(_ screen: String) -> Int {
        let lines = shownLines(screen)
        guard let start = lines.lastIndex(where: isPrompt) else { return 0 }
        return lines[start...].joined(separator: "\n").components(separatedBy: "[Image #").count - 1
    }

    /// Letters and digits only, so a wrapped and styled answer still matches its Markdown.
    static func squash(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter(CharacterSet.alphanumerics.contains)))
    }

    /// The end of the pane's text, with its styles.
    private func screen(_ kind: String, _ target: String) throws -> String {
        let shown = kind == "tmux" ? try run("tmux", "capture-pane", "-e", "-p", "-t", target)
            : try run("rex", "capture", "-b", target, "--format=vt", "--trim")
        return String(shown.suffix(60_000))
    }

    /// The name of the program in front in the pane.
    private func program(_ kind: String, _ target: String) throws -> String {
        kind == "tmux" ? try run("tmux", "display-message", "-p", "-t", target, "#{pane_current_command}").trimmed
            : try rex("block", "call", "-b", target, "process").row("foreground").text("name")
    }

    // MARK: Codex

    /// Every pane with Codex in front, as its place and folder.
    private func codexPanes() -> [(place: String, folder: String)] {
        var panes: [(place: String, folder: String)] = []
        for line in (try? run("tmux", "list-panes", "-a", "-F", "#{pane_id}\t#{pane_current_command}\t#{pane_current_path}"))?.lines ?? [] {
            let parts = line.components(separatedBy: "\t")
            if parts.count == 3, parts[1] == "codex" { panes.append(("tmux:\(parts[0])", parts[2])) }
        }
        for session in (try? rex("ls", "--json"))?.rows("sessions") ?? [] {
            for block in (try? rex("block", "ls", "-s", session.text("session_id"), "--json"))?.rows("blocks") ?? [] {
                let front = (try? rex("block", "call", "-b", block.text("block_id"), "process"))?.row("foreground") ?? [:]
                if front.text("name") == "codex" { panes.append(("rex:\(block.text("block_id"))", front.text("cwd"))) }
            }
        }
        return panes
    }

    /// The place of a Codex session. Its hooks run in a background process that every terminal shares, so they cannot name the pane:
    /// we look for the one whose folder is the session's and whose screen shows `words`, the end of its last message.
    /// Without `exact`, the only Codex in the folder will do.
    func findCodex(folder: String, words: String, exact: Bool) throws -> String {
        func real(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
        let here = codexPanes().filter { real($0.folder) == real(folder) }.map(\.place)
        let tail = String(Self.squash(words).suffix(60))
        let shown = try here.filter { place in
            let (kind, target) = try Self.split(place)
            return try !tail.isEmpty && Self.squash(screen(kind, target).lines.map(Self.typed).joined(separator: "\n")).contains(tail)
        }
        if shown.count == 1 { return shown[0] }
        if !exact, here.count == 1 { return here[0] }
        throw Refusal(shown.isEmpty ? "No terminal shows this Codex session now" : "More than one Codex terminal shows this session")
    }

    // MARK: Reply

    /// `text` without control characters, so it cannot end the paste and press keys.
    static func clean(_ text: String) -> String {
        let kept = text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !($0.value < 0x20 || (0x7f...0x9f).contains($0.value))
        }
        return String(String.UnicodeScalarView(kept)).trimmed
    }

    private static let image = try! NSRegularExpression(pattern: #"\[Image: (/[^\]\n]+\.(?:png|jpg|gif|webp))\]"#)

    /// `text` cut at its images, which the page writes as `[Image: /path.png]`.
    static func pieces(_ text: String) -> [(text: String, isImage: Bool)] {
        let source = text as NSString
        var out: [(text: String, isImage: Bool)] = [], at = 0
        for match in image.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            out.append((source.substring(with: NSRange(location: at, length: match.range.location - at)), false))
            out.append((source.substring(with: match.range(at: 1)), true))
            at = match.range.upperBound
        }
        out.append((source.substring(from: at), false))
        return out.filter { !$0.text.isEmpty }
    }

    /// A bracketed paste is text also in vim's normal mode.
    private func paste(_ kind: String, _ target: String, _ text: String) throws {
        if kind == "rex" {
            try run("rex", "send", "-b", target, text: "\u{1b}[200~\(text)\u{1b}[201~")
            return
        }
        Self.typing.lock()
        defer { Self.typing.unlock() }
        try run("tmux", "load-buffer", "-b", "starscream", "-", text: text)
        try run("tmux", "paste-buffer", "-p", "-r", "-d", "-b", "starscream", "-t", target)
    }

    /// Pastes `text` at the agent's prompt and presses Return. A prompt with a draft or an open menu is left alone.
    /// Both agents attach an image when its path is a paste of its own. An image that does not attach stays as a path, which the agent can read.
    func reply(at place: String, tool: String, text: String) throws {
        let (kind, target) = try Self.split(place)
        guard kind != "app" else { throw Refusal("Starscream can type only in tmux and Rex. Open the session to reply there") }
        // Without this check a reply could run as a shell command.
        guard try program(kind, target) == (tool == "codex" ? "codex" : "claude") else { throw Refusal("The session no longer runs in that terminal") }
        guard Self.promptFree(try screen(kind, target)) else { throw Refusal("The terminal's prompt already holds text or a menu. Finish that first") }
        var images = 0
        for piece in Self.pieces(text) {
            try paste(kind, target, piece.text)
            guard piece.isImage else { continue }
            images += 1
            for _ in 0..<12 {  // The agent reads the file first, and later text must not overtake it.
                pause(0.25)
                if Self.imagesAtPrompt(try screen(kind, target)) >= images { break }
            }
        }
        pause(0.4)  // A Return in the same read as the paste would be a line of it.
        if kind == "tmux" { try run("tmux", "send-keys", "-t", target, "Enter") } else { try run("rex", "send-key", "-b", target, "enter") }
    }

    // MARK: Bring forward

    func open(_ link: String) throws { try run("open", link) }
    private func openApp(_ bundle: String) throws { try run("open", "-b", bundle) }

    /// Selects the block's session, window and pane in the Rex app, then brings Rex forward.
    private func showRex(_ block: String) throws {
        let found = try rex("block", "inspect", block, "--json"), session = found.text("session_id"), inner = found.row("block")
        guard !session.isEmpty else { throw Refusal("Rex no longer has this session") }
        try run("rex", "focus", "-s", session, inner.text("block_id"))
        if let app = try rex("client", "ls", "--json").rows("clients").first(where: { $0.row("info").text("kind") == "app" }) {
            try run("rex", "-C", app.text("client_id"), "do", "session.select", "session_id=\(session)", "window_id=\(inner.text("window_id"))")
        }
        try openApp(Self.rexApp)
    }

    /// One environment variable of a process of this user, or "".
    private func variable(_ pid: String, _ name: String) throws -> String {
        try run("ps", "-wwE", "-o", "command=", "-p", pid).components(separatedBy: .whitespacesAndNewlines)
            .first { $0.hasPrefix("\(name)=") }.map { String($0.dropFirst(name.count + 1)) } ?? ""
    }

    /// Selects the pane, then brings forward the terminal that shows its session. A session that no terminal shows opens in a new Rex tab.
    private func showTmux(_ pane: String) throws {
        let session = try run("tmux", "display-message", "-p", "-t", pane, "#{session_id}").trimmed
        try run("tmux", "select-window", "-t", pane)
        try run("tmux", "select-pane", "-t", pane)
        let clients = try run("tmux", "list-clients", "-t", session, "-F", "#{client_activity} #{client_pid}").lines.filter { !$0.isEmpty }.sorted()
        guard let pid = clients.last?.components(separatedBy: " ").last else {
            try run("rex", "run", "--", "tmux", "attach-session", "-t", session)
            return try openApp(Self.rexApp)
        }
        let block = try variable(pid, "REX_BLOCK")
        if !block.isEmpty { return try showRex(block) }
        let bundle = try variable(pid, "__CFBundleIdentifier")
        guard !bundle.isEmpty else { throw Refusal("The pane is selected, but Starscream cannot tell which terminal app shows it") }
        try openApp(bundle)
    }

    /// Brings the terminal of `place` forward.
    func show(_ place: String) throws {
        let (kind, target) = try Self.split(place)
        switch kind {
        case "tmux": try showTmux(target)
        case "rex": try showRex(target)
        default: try openApp(target)
        }
    }
}
