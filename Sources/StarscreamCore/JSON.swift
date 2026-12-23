import Foundation

/// One JSON object. Session files and hooks belong to other tools, so every field can be missing or have another type.
public typealias Row = [String: Any]

public extension Row {
    func text(_ key: String) -> String { self[key] as? String ?? "" }
    func flag(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func row(_ key: String) -> Row { self[key] as? Row ?? [:] }
    func rows(_ key: String) -> [Row] { (self[key] as? [Any] ?? []).compactMap { $0 as? Row } }
}

public enum JSON {
    public static func row(_ data: Data) -> Row? { (try? JSONSerialization.jsonObject(with: data)) as? Row }

    /// Sorted keys, so the same value always gives the same text: the page redraws only when the text changes.
    public static func data(_ value: Any, pretty: Bool = false) -> Data {
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]
        return (try? JSONSerialization.data(withJSONObject: value, options: pretty ? options.union(.prettyPrinted) : options)) ?? Data("null".utf8)
    }
}

public extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// A tool can end a line with CR LF, which Swift reads as one character, so a split at "\n" would miss it.
    var lines: [String] { replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") }
    func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
}
