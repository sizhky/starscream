import Foundation

public enum HaloRequest {
    public static func accepts(_ data: Data) -> Bool {
        guard let parts = requestLineParts(data), parts.count == 3 else { return false }
        let versionAccepted = parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0"
        return parts[0] == "POST"
            && URLComponents(string: "http://localhost\(parts[1])")?.path == "/halo"
            && versionAccepted
    }

    public static func applicationBundleIdentifier(_ data: Data) -> String? {
        guard let parts = requestLineParts(data), parts.count == 3,
              let components = URLComponents(string: "http://localhost\(parts[1])")
        else {
            return nil
        }
        return components.queryItems?.first(where: { $0.name == "app" })?.value
    }

    public static func response(accepted: Bool) -> Data {
        let status = accepted ? "204 No Content" : "404 Not Found"
        return Data(
            "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                .utf8
        )
    }

    private static func requestLineParts(_ data: Data) -> [Substring]? {
        guard let request = String(data: data, encoding: .utf8),
              let firstLine = request.components(separatedBy: "\r\n").first
        else {
            return nil
        }
        return firstLine.split(separator: " ")
    }
}
