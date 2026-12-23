import Foundation

/// A finished or failed reply, by id: the tool keeps the text, and each read takes it from there.
/// `project` is a folder, or a Sutragana project id. `turn` and `url` come only from Sutragana.
/// A failed Sutragana reply has no saved turn, so its event holds the `question` and the `error`.
struct Event: Codable, Equatable {
    var tool: String, session: String
    var project = "", place = "", turn = "", question = "", error = "", url = "", at = ""
    var llm: [String: String]?

    static let tools = ["claude-code", "codex", "sutragana"]

    init?(_ row: Row) {
        guard Self.tools.contains(row.text("tool")), !row.text("session").isEmpty else { return nil }
        (tool, session) = (row.text("tool"), row.text("session"))
        (project, place, turn) = (row.text("project"), row.text("place"), row.text("turn"))
        (question, error, url, at) = (row.text("question"), row.text("error"), row.text("url"), row.text("at"))
        llm = row.row("llm").compactMapValues { $0 as? String }
    }

    var row: Row { JSON.row((try? JSONEncoder().encode(self)) ?? Data()) ?? [:] }
}

/// A tool call that waits for the user, as the PermissionRequest hook got it. `agent` is the sub-agent that asks.
struct Ask {
    let event: Event, name: String, input: Row, agent: String, pid: Int32

    init?(_ row: Row) {
        guard let event = Event(row), event.tool != "sutragana", !row.text("name").isEmpty else { return nil }
        self.event = event
        (name, input, agent) = (row.text("name"), row.row("input"), row.text("agent"))
        pid = Int32(clamping: row["pid"] as? Int ?? 0)
    }

    var isQuestion: Bool { name == "AskUserQuestion" && !input.rows("questions").isEmpty }
}

/// What the user chose. `elsewhere` hands the ask back to the tool's own prompt. `answers` maps each question to its answer.
struct Decision {
    let choice: String, answers: [String: String]?, message: String

    init?(_ row: Row) {
        choice = row.text("choice")
        guard ["allow", "deny", "elsewhere"].contains(choice) else { return nil }
        answers = row["answers"] as? [String: String]
        message = row.text("message")
    }

    /// The decision as Claude Code and Codex read it.
    func output(for ask: Ask) -> Row {
        var decision: Row = ["behavior": choice]
        if choice == "deny" {
            decision["message"] = message.trimmed.isEmpty ? "The user denied this." : message.trimmed
        } else if let answers {
            decision["updatedInput"] = ask.input.merging(["answers": answers]) { $1 }
        }
        return ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision] as Row]
    }
}

enum Cards {
    /// Where a session runs, by the name its file holds. Any other name, such as sdk-cli or codex_exec, is a headless run: no reader waits.
    static let apps = ["cli": "claude-code", "claude-desktop": "claude-desktop",
                       "codex-tui": "codex", "codex_cli_rs": "codex", "Codex Desktop": "codex-desktop"]

    /// A desktop app's cards come from its CLI's hooks.
    static func hookTool(_ tool: String) -> String { ["claude-desktop": "claude-code", "codex-desktop": "codex"][tool] ?? tool }

    /// What a card can do. `draft` fills the app's prompt, and the user sends it there.
    static func abilities(_ app: String, _ place: String) -> [String] {
        switch app {
        case "codex-desktop": ["open", "draft"]
        case "claude-desktop": ["open"]
        case "codex": ["open", "reply"]
        default: place.hasPrefix("tmux:") || place.hasPrefix("rex:") ? ["open", "reply"] : place.isEmpty ? [] : ["open"]
        }
    }

    /// `completed`, `input_needed` or `failed`: the band of the card.
    static func kind(_ answer: String, failed: Bool) -> String {
        failed ? "failed" : answer.matches(#"(?m)^```sutragana-(?:questions|dimensions)[ \t]*$"#) ? "input_needed" : "completed"
    }

    /// `text` as a code block that no backticks inside it can end.
    static func fenced(_ text: String, _ info: String = "") -> String {
        var run = 0, longest = 0
        for ch in text { run = ch == "`" ? run + 1 : 0; longest = max(longest, run) }
        let mark = String(repeating: "`", count: max(3, longest + 1))
        return "\(mark)\(info)\n\(text)\n\(mark)"
    }

    /// The whole request as Markdown. Nothing is cut, because the user approves what is shown.
    static func request(_ name: String, _ input: Row) -> String {
        var rest = input, parts: [String] = []
        func take(_ key: String) -> String? {
            guard let text = rest[key] as? String else { return nil }
            rest[key] = nil
            return text
        }
        if name == "ExitPlanMode", let plan = take("plan") { parts.append(plan) }
        if let text = take("description") { parts.append(text) }
        if let text = take("file_path") { parts.append("`\(text)`") }
        if let text = take("command") { parts.append(fenced(text, "sh")) }
        if let text = take("content") { parts.append(fenced(text)) }
        if rest["old_string"] is String, rest["new_string"] is String, let old = take("old_string"), let new = take("new_string") {
            parts.append(fenced((old.lines.map { "- \($0)" } + new.lines.map { "+ \($0)" }).joined(separator: "\n"), "diff"))
        }
        if !rest.isEmpty { parts.append(fenced(String(decoding: JSON.data(rest, pretty: true), as: UTF8.self), "json")) }
        return parts.joined(separator: "\n\n")
    }
}

/// The glow of a card. Sutragana's colours apply when it has any, so a model looks the same in both apps.
struct ModelColours {
    var seed = "starscream", overrides: [String: String] = [:]

    init(file: URL? = nil) {
        guard let file, let data = try? Data(contentsOf: file), let saved = JSON.row(data) else { return }
        if !saved.text("seed").isEmpty { seed = saved.text("seed") }
        overrides = saved.row("overrides").compactMapValues { $0 as? String }
    }

    /// The name of a Claude model in Sutragana's picker: `claude-opus-5-6` is `opus`.
    static func alias(_ model: String) -> String {
        model.replacingOccurrences(of: #"^claude-|-\d.*$"#, with: "", options: .regularExpression)
    }

    /// The model's own colour, else a hue hashed (FNV-1a over UTF-16) from the seed and `provider:model`, as Sutragana's providers.ts does.
    func colour(_ provider: String, _ model: String) -> String {
        let key = "\(provider):\(model)"
        if let own = overrides[key], !own.isEmpty { return own }
        var hash: UInt32 = 0x811C_9DC5
        for unit in (seed + key).utf16 { hash = (hash ^ UInt32(unit)) &* 0x0100_0193 }
        let hue = Double(hash % 360), s = 0.6, l = 0.55
        func channel(_ n: Double) -> Int {
            let k = (n + hue / 30).truncatingRemainder(dividingBy: 12)
            return Int((l - s * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1))) * 255 + 0.5)
        }
        return String(format: "#%02x%02x%02x", channel(0), channel(8), channel(4))
    }
}
