import CodexHaloCore
import Darwin
import Foundation

final class LocalHTTPCompletionSource: CodexCompletionSource, @unchecked Sendable {
    var onCompletion: (@MainActor @Sendable (String?) -> Void)?

    private let queue = DispatchQueue(label: "CodexHalo.LocalHTTP")
    private var socketDescriptor: Int32 = -1
    private var source: DispatchSourceRead?

    func start() throws {
        guard socketDescriptor == -1 else { return }
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.EIO) }

        var enabled: Int32 = 1
        setsockopt(
            descriptor,
            SOL_SOCKET,
            SO_REUSEADDR,
            &enabled,
            socklen_t(MemoryLayout<Int32>.size)
        )

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(19421).bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(
                    descriptor,
                    $0,
                    socklen_t(MemoryLayout<sockaddr_in>.size)
                )
            }
        }
        guard bindResult == 0, listen(descriptor, 8) == 0 else {
            Darwin.close(descriptor)
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)

        socketDescriptor = descriptor
        let readSource = DispatchSource.makeReadSource(
            fileDescriptor: descriptor,
            queue: queue
        )
        readSource.setEventHandler { [weak self] in self?.acceptConnections() }
        readSource.setCancelHandler { Darwin.close(descriptor) }
        source = readSource
        readSource.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        socketDescriptor = -1
    }

    private func acceptConnections() {
        while true {
            let client = accept(socketDescriptor, nil, nil)
            guard client >= 0 else { return }
            handle(client)
        }
    }

    private func handle(_ client: Int32) {
        defer { Darwin.close(client) }
        _ = fcntl(client, F_SETFL, 0)
        var noSignal: Int32 = 1
        setsockopt(
            client,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &noSignal,
            socklen_t(MemoryLayout<Int32>.size)
        )
        var buffer = [UInt8](repeating: 0, count: 8_192)
        let count = recv(client, &buffer, buffer.count, 0)
        guard count > 0 else { return }
        let accepted = HaloRequest.accepts(Data(buffer.prefix(count)))
        HaloRequest.response(accepted: accepted).withUnsafeBytes {
            _ = send(client, $0.baseAddress, $0.count, 0)
        }
        if accepted {
            let bundleIdentifier = HaloRequest.applicationBundleIdentifier(
                Data(buffer.prefix(count))
            )
            let completion = onCompletion
            DispatchQueue.main.async { completion?(bundleIdentifier) }
        }
    }
}
