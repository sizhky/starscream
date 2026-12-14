import Foundation

/// A request that reached the local trigger.
/// `show` adds a halo; `dismiss` clears the halo of one source.
/// `color` is a `#rrggbb` hex that overrides the application colour for this halo.
public enum HaloEvent: Equatable, Sendable {
    case show(bundleIdentifier: String?, source: String?, label: String?, kind: HaloEventKind = .completed, color: String? = nil)
    case dismiss(source: String)
}

public enum HaloRequest {
    /// Reads `POST /halo?app=&source=&label=&event=&color=` and `POST /halo/dismiss?source=`.
    /// Returns nil for every other request.
    public static func event(_ data: Data) -> HaloEvent? {
        guard let parts = requestLineParts(data), parts.count == 3,
              parts[0] == "POST",
              parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0",
              let components = URLComponents(string: "http://localhost\(parts[1])")
        else {
            return nil
        }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        switch components.path {
        case "/halo":
            return .show(
                bundleIdentifier: value("app"),
                source: value("source"),
                label: value("label"),
                kind: HaloEventKind(query: value("event")),
                color: value("color")
            )
        case "/halo/dismiss":
            return value("source").map { .dismiss(source: $0) }
        default:
            return nil
        }
    }

    public static func response(accepted: Bool) -> Data {
        let status = accepted ? "204 No Content" : "404 Not Found"
        return Data(
            "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                .utf8
        )
    }

    /// Characters that pass unescaped in one query value.
    /// `urlQueryAllowed` keeps `&`, `=` and `+`, which split or change a value.
    public static let queryValueAllowed = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"
    )

    private static func requestLineParts(_ data: Data) -> [Substring]? {
        guard let request = String(data: data, encoding: .utf8),
              let firstLine = request.components(separatedBy: "\r\n").first
        else {
            return nil
        }
        return firstLine.split(separator: " ")
    }
}
