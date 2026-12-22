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
    /// A hook that already runs the script is pointed at `hookPath`,
    /// so a moved app bundle replaces its stale path.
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
            let command = "\(shellQuote(hookPath)) \(event.argument)"
            var entries = hooks[event.name] as? [[String: Any]] ?? []
            var found = false
            for (index, entry) in entries.enumerated() {
                guard var commands = entry["hooks"] as? [[String: Any]] else { continue }
                for (slot, hook) in commands.enumerated()
                where (hook["command"] as? String)?.contains(scriptName) == true {
                    found = true
                    guard hook["command"] as? String != command else { continue }
                    commands[slot]["command"] = command
                    changed = true
                }
                entries[index]["hooks"] = commands
            }
            if !found {
                var entry: [String: Any] = [
                    "hooks": [["type": "command", "command": command, "async": true]],
                ]
                entry["matcher"] = event.matcher
                entries.append(entry)
                changed = true
            }
            hooks[event.name] = entries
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
