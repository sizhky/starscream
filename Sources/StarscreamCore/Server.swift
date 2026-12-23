import Darwin
import Foundation

/// One HTTP request. `target` is the path with its query, as it was sent.
struct Request {
    var method = "GET", target = "/", headers: [String: String] = [:], body = Data()
    /// Whether the client closed the connection.
    var gone: () -> Bool = { false }

    var path: String { parts?.path ?? "/" }
    var query: [String: String] {
        Dictionary((parts?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { first, _ in first }
    }
    private var parts: URLComponents? { URLComponents(string: "http://x\(target)") }

    /// The request line and headers; nil when they are not HTTP. Header names are lowercase.
    init?(head: String) {
        let lines = head.lines, first = (lines.first ?? "").components(separatedBy: " ")
        guard first.count == 3, first[1].hasPrefix("/") else { return nil }
        (method, target) = (first[0], first[1])
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = String(line[line.index(after: colon)...]).trimmed
        }
    }

    init(_ method: String, _ target: String, _ headers: [String: String] = [:], _ body: Data = Data()) {
        (self.method, self.target, self.headers, self.body) = (method, target, headers, body)
    }
}

struct Response {
    var status = 200, type = "application/json", body = Data(), keep = false

    static func json(_ value: Any, _ status: Int = 200) -> Response { Response(status: status, body: JSON.data(value)) }
    static func refused(_ refusal: Refusal) -> Response { json(["detail": refusal.text], refusal.status) }
    static let ok = json(["ok": true]), none = Response(status: 204)

    var bytes: Data {
        let words = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 409: "Conflict"][status] ?? "Status"
        let head = ["HTTP/1.1 \(status) \(words)", "Content-Type: \(type)", "Content-Length: \(body.count)", "Connection: close",
                    "Cache-Control: \(keep ? "max-age=31536000, immutable" : "no-store")", "X-Content-Type-Options: nosniff"]
        return Data((head.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
    }
}

/// A small HTTP server for this Mac only. Each connection has its own thread and one request,
/// so the hook of a waiting tool call can simply block until the user decides.
final class Server {
    static let mostBody = 40 << 20
    private var listener: Int32 = -1

    /// Listens on 127.0.0.1. It fails when another program holds the port.
    func start(port: UInt16, handle: @escaping (Request) -> Response) throws {
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var yes: Int32 = 1
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(listener, F_SETFD, FD_CLOEXEC)  // A tmux or open command must not inherit the port.
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(listener, 64) == 0 else {
            let reason = String(cString: strerror(errno))
            close(listener)
            throw Refusal("Port \(port) is not free: \(reason)")
        }
        let listener = listener
        Self.thread {
            while true {
                let client = accept(listener, nil, nil)
                guard client >= 0 else {
                    if errno == EBADF || errno == EINVAL { return }
                    usleep(50_000)  // Out of file descriptors: wait for a connection to end.
                    continue
                }
                _ = fcntl(client, F_SETFD, FD_CLOEXEC)
                Self.thread { Self.serve(client, handle) }
            }
        }
    }

    private static func thread(_ work: @escaping () -> Void) {
        let thread = Thread(block: work)
        thread.stackSize = 1 << 20
        thread.start()
    }

    private static func serve(_ client: Int32, _ handle: (Request) -> Response) {
        defer { close(client) }
        var yes: Int32 = 1, wait = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        guard var request = read(client) else { return }
        request.gone = {
            var byte: UInt8 = 0
            let count = recv(client, &byte, 1, MSG_PEEK | MSG_DONTWAIT)
            return count == 0 || (count < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR)
        }
        write(client, handle(request).bytes)
    }

    private static func write(_ client: Int32, _ data: Data) {
        data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = send(client, bytes.baseAddress! + sent, bytes.count - sent, 0)
                guard count > 0 else { return }
                sent += count
            }
        }
    }

    private static func read(_ client: Int32) -> Request? {
        var data = Data(), chunk = [UInt8](repeating: 0, count: 64 << 10)
        func more() -> Bool {
            let count = recv(client, &chunk, chunk.count, 0)
            guard count > 0 else { return false }
            data.append(contentsOf: chunk[..<count])
            return true
        }
        var end = data.range(of: Data("\r\n\r\n".utf8))
        while end == nil {
            guard data.count < 64 << 10, more() else { return nil }
            end = data.range(of: Data("\r\n\r\n".utf8))
        }
        guard let end, var request = Request(head: String(decoding: data[..<end.lowerBound], as: UTF8.self)) else { return nil }
        let length = Int(request.headers["content-length"] ?? "0") ?? -1
        guard (0...mostBody).contains(length) else { return nil }
        // curl waits for this line before it sends a large body, such as an approval of a long file.
        if request.headers["expect"]?.lowercased() == "100-continue" { write(client, Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)) }
        while data.count - end.upperBound < length { guard more() else { return nil } }
        request.body = data.subdata(in: end.upperBound..<(end.upperBound + length))
        return request
    }
}
