import Foundation

/// What a card shows of a session. `answer` is nil until a finished reply ends the session.
struct Found: Equatable {
    var title = "", question = "", answer: String?, model: String?, entrypoint: String?, failed = false
}

/// The session files of Claude Code and Codex: one JSON row per line. Both formats are internal to their tool,
/// so a row that we cannot read is skipped.
enum Sessions {
    static func entries(_ data: Data) -> [Row] { data.split(separator: 10).compactMap { JSON.row($0) } }

    static func isID(_ id: String) -> Bool { id.matches("^[A-Za-z0-9-]+$") }

    // MARK: Claude Code

    /// User rows that the CLI writes itself.
    private static let generated = ["<command-", "<local-command", "<system-reminder", "<task-notification", "Caveat:"]

    private static func textBlocks(_ message: Row) -> String {
        message.text("content").isEmpty
            ? message.rows("content").filter { $0.text("type") == "text" }.map { $0.text("text") }.joined(separator: "\n\n")
            : message.text("content")
    }

    /// The typed prompt of a user row, or nil for a tool result and for generated text.
    static func prompt(_ entry: Row) -> String? {
        guard entry.text("type") == "user", !entry.flag("isMeta"), !entry.flag("isSidechain") else { return nil }
        let message = entry.row("message")
        guard !message.rows("content").contains(where: { $0.text("type") == "tool_result" }) else { return nil }
        let text = textBlocks(message).trimmed
        return text.isEmpty || generated.contains(where: text.hasPrefix) ? nil : text
    }

    static func said(_ entry: Row) -> String {
        entry.text("type") == "assistant" && !entry.flag("isSidechain") ? textBlocks(entry.row("message")).trimmed : ""
    }

    /// The user and assistant rows of the main conversation.
    private static func talk(_ entries: [Row]) -> [Row] {
        entries.filter { ["user", "assistant"].contains($0.text("type")) && !$0.flag("isMeta") && !$0.flag("isSidechain") }
    }

    /// The last model that wrote. The CLI signs its own rows, such as an API error, as `<synthetic>`.
    private static func model(_ talk: [Row]) -> String? {
        talk.reversed().lazy.map { $0.row("message").text("model") }.first { !$0.isEmpty && $0 != "<synthetic>" }
    }

    private static func title(_ entries: [Row], _ first: String?) -> String {
        entries.last { $0.text("type") == "custom-title" && !$0.text("customTitle").isEmpty }?.text("customTitle")
            ?? first.map { String($0.prefix(60)) } ?? "Claude session"
    }

    /// The reply that ends a session; nil while a prompt or a tool call waits.
    static func lastReply(_ entries: [Row]) -> Found? {
        let talk = talk(entries), questions = talk.compactMap(prompt)
        guard let last = talk.last, !questions.isEmpty, !said(last).isEmpty else { return nil }
        let message = last.row("message"), id = message.text("id"), stop = message.text("stop_reason")
        guard !stop.isEmpty, stop != "tool_use" else { return nil }
        // The CLI writes each content block of one message as its own row.
        let blocks = id.isEmpty ? [last] : talk.filter { $0.row("message").text("id") == id }
        return Found(title: title(entries, questions.first), question: questions.last!,
                     answer: blocks.map(said).filter { !$0.isEmpty }.joined(separator: "\n\n"),
                     model: model(talk), entrypoint: last["entrypoint"] as? String, failed: last.flag("isApiErrorMessage"))
    }

    /// What a card that waits for the user shows of its Claude Code session.
    static func facts(_ entries: [Row]) -> Found? {
        let talk = talk(entries), questions = talk.compactMap(prompt)
        return Found(title: title(entries, questions.first), question: questions.last ?? "", model: model(talk),
                     entrypoint: talk.reversed().lazy.compactMap { $0["entrypoint"] as? String }.first)
    }

    /// Whether the terminal already settled a tool call that waited at `since`: its result is in the session file.
    /// A result from before `since` belongs to an earlier call with the same input.
    static func settled(_ entries: [Row], tool: String, input: Row, since: Date) -> Bool {
        let blocks = entries.flatMap { entry in entry.row("message").rows("content").map { (entry, $0) } }
        let calls = blocks.map(\.1).filter { $0.text("type") == "tool_use" && $0.text("name") == tool }
        let same = calls.filter { call in call.row("input").allSatisfy { key, value in (input[key] as? NSObject)?.isEqual(value) == true } }
        guard let call = (same.isEmpty ? calls : same).last,
              let ended = blocks.first(where: { $0.1.text("type") == "tool_result" && $0.1.text("tool_use_id") == call.text("id") })?.0,
              let at = date(ended.text("timestamp")) else { return false }
        return at >= since
    }

    static func date(_ stamp: String) -> Date? {
        let format = ISO8601DateFormatter()
        if let date = format.date(from: stamp) { return date }
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: stamp)
    }

    // MARK: Codex

    /// The text of a Codex message, or "" for the instructions that Codex adds as a user message.
    private static func codexText(_ message: Row) -> String {
        let text = message.rows("content").filter { ["input_text", "output_text"].contains($0.text("type")) }
            .map { $0.text("text") }.joined(separator: "\n\n").trimmed
        let added = message.text("role") == "user" && (text.hasPrefix("# AGENTS.md instructions") || text.hasPrefix("<environment_context>"))
        return added ? "" : text
    }

    /// A Codex session. One that another agent started has the entrypoint `subagent`.
    static func codex(_ entries: [Row]) -> Found? {
        func payloads(_ type: String) -> [Row] { entries.filter { $0.text("type") == type }.map { $0.row("payload") } }
        let meta = payloads("session_meta").first ?? [:]
        let items = payloads("response_item").filter { $0.text("type") != "reasoning" }
        let questions = items.filter { $0.text("role") == "user" }.map(codexText).filter { !$0.isEmpty }
        let last = items.last ?? [:]
        let ended = last.text("role") == "assistant" && last.text("phase") != "commentary" && !questions.isEmpty
        let answer = ended ? codexText(last) : ""
        return Found(title: questions.first.map { String($0.prefix(60)) } ?? "Codex session", question: questions.last ?? "",
                     answer: answer.isEmpty ? nil : answer,
                     model: payloads("turn_context").last { !$0.text("model").isEmpty }?.text("model"),
                     entrypoint: meta["source"] is String ? meta["originator"] as? String : "subagent")
    }
}

/// Finds session files and reads them. The desk page asks every few seconds, so a file is read again only after a save.
final class SessionFiles {
    let home: URL
    private let env: [String: String]
    private let lock = NSLock()
    private var paths: [String: URL] = [:]
    private var read: [String: (saved: Date, found: Found?)] = [:]

    init(home: URL, env: [String: String]) {
        self.home = home
        self.env = env
    }

    private func folder(_ variable: String, _ name: String) -> URL {
        env[variable].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? home.appendingPathComponent(name)
    }

    static func saved(_ url: URL) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    static func children(_ url: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    }

    /// The file of a session in any project folder.
    func file(_ tool: String, _ id: String) -> URL? {
        guard Sessions.isID(id) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let key = "\(tool):\(id)"
        if let known = paths[key], FileManager.default.fileExists(atPath: known.path) { return known }
        let found: [URL]
        if tool == "codex" {
            let days = Self.children(folder("CODEX_HOME", ".codex").appendingPathComponent("sessions")).flatMap(Self.children).flatMap(Self.children)
            found = days.flatMap(Self.children).filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.lastPathComponent.hasSuffix("-\(id).jsonl") }
        } else {
            found = Self.children(folder("CLAUDE_CONFIG_DIR", ".claude").appendingPathComponent("projects"))
                .map { $0.appendingPathComponent("\(id).jsonl") }.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
        paths[key] = found.max { (Self.saved($0) ?? .distantPast) < (Self.saved($1) ?? .distantPast) }
        return paths[key]
    }

    /// `parse` of the session's rows. `name` keeps two parsers of one file apart.
    func found(_ tool: String, _ id: String, _ name: String, _ parse: ([Row]) -> Found?) -> Found? {
        guard let url = file(tool, id), let saved = Self.saved(url) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let key = "\(name):\(url.path)"
        if let kept = read[key], kept.saved == saved { return kept.found }
        guard let data = try? Data(contentsOf: url) else { return nil }
        if read.count > 200 { read = [:] }
        let found = parse(Sessions.entries(data))
        read[key] = (saved, found)
        return found
    }
}
