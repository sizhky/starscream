import Foundation

public enum CodexNotification {
    public static func isTurnCompletion(arguments: [String]) -> Bool {
        guard let raw = arguments.last,
              let data = raw.data(using: .utf8),
              let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return arguments.isEmpty
        }
        guard let type = payload["type"] as? String else {
            return true
        }
        return type == "agent-turn-complete" || type == "turn.completed"
    }
}
