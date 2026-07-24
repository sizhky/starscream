import Foundation

public enum ClaudeHookInstallerError: Error {
    case invalidSettings
}

public enum ClaudeHookInstaller {
    public static func install(
        in data: Data,
        triggerPath: String,
        bundleIdentifier: String
    ) throws -> Data {
        guard var root = try JSONSerialization.jsonObject(with: data)
                as? [String: Any]
        else {
            throw ClaudeHookInstallerError.invalidSettings
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        var stop = hooks["Stop"] as? [[String: Any]] ?? []
        let existingData = try JSONSerialization.data(withJSONObject: stop)
        let existing = String(decoding: existingData, as: UTF8.self)
        guard !existing.contains("CodexHaloTrigger")
                || !existing.contains(bundleIdentifier)
        else {
            return data
        }

        let command = "\(shellQuote(triggerPath)) --app \(shellQuote(bundleIdentifier))"
        stop.append([
            "hooks": [[
                "type": "command",
                "command": command,
                "async": true,
            ]],
        ])
        hooks["Stop"] = stop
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
