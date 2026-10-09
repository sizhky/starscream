import Foundation

public enum ClaudeHookInstallerError: Error {
    case invalidSettings
}

public enum ClaudeHookInstaller {
    /// Claude Code events that call the hook script, with the hook matcher
    /// and the argument that names the event in the halo label.
    static let events: [(name: String, matcher: String?, argument: String)] = [
        ("Stop", nil, "stop"),
        ("Notification", "permission_prompt", "permission"),
    ]

    /// Adds one hook per event that runs `hookPath`. Existing hooks stay.
    /// An event that already runs the script is left unchanged.
    public static func install(in data: Data, hookPath: String) throws -> Data {
        guard var root = try JSONSerialization.jsonObject(with: data)
                as? [String: Any]
        else {
            throw ClaudeHookInstallerError.invalidSettings
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let scriptName = URL(fileURLWithPath: hookPath).lastPathComponent
        var changed = false
        for event in events {
            var entries = hooks[event.name] as? [[String: Any]] ?? []
            let existing = String(
                decoding: try JSONSerialization.data(withJSONObject: entries),
                as: UTF8.self
            )
            guard !existing.contains(scriptName) else { continue }
            var entry: [String: Any] = [
                "hooks": [[
                    "type": "command",
                    "command": "\(shellQuote(hookPath)) \(event.argument)",
                    "async": true,
                ]],
            ]
            entry["matcher"] = event.matcher
            entries.append(entry)
            hooks[event.name] = entries
            changed = true
        }
        guard changed else { return data }
        root["hooks"] = hooks
        return try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ) + Data("\n".utf8)
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
