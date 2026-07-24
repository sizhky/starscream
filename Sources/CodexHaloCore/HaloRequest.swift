import Foundation

public enum HaloRequest {
    public static func accepts(_ data: Data) -> Bool {
        guard let request = String(data: data, encoding: .utf8),
              let firstLine = request.split(separator: "\r\n", maxSplits: 1).first
        else {
            return false
        }
        return firstLine == "POST /halo HTTP/1.1"
            || firstLine == "POST /halo HTTP/1.0"
    }

    public static func response(accepted: Bool) -> Data {
        let status = accepted ? "204 No Content" : "404 Not Found"
        return Data(
            "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                .utf8
        )
    }
}
