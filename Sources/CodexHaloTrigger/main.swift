import CodexHaloCore
import Darwin
import Foundation

private func post(path: String) -> Bool {
    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    guard descriptor >= 0 else { return false }
    defer { Darwin.close(descriptor) }
    var noSignal: Int32 = 1
    setsockopt(
        descriptor,
        SOL_SOCKET,
        SO_NOSIGPIPE,
        &noSignal,
        socklen_t(MemoryLayout<Int32>.size)
    )

    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = in_port_t(19421).bigEndian
    address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

    let connected = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    guard connected == 0 else { return false }

    let request = Data(
        "POST \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            .utf8
    )
    request.withUnsafeBytes {
        _ = send(descriptor, $0.baseAddress, $0.count, 0)
    }
    var response = [UInt8](repeating: 0, count: 128)
    let count = recv(descriptor, &response, response.count, 0)
    return count > 0 && String(decoding: response.prefix(count), as: UTF8.self)
        .contains("204 No Content")
}

private func path(_ route: String, query: [(String, String?)]) -> String {
    let pairs = query.compactMap { name, value in
        value.map {
            name + "=" + ($0.addingPercentEncoding(
                withAllowedCharacters: HaloRequest.queryValueAllowed
            ) ?? $0)
        }
    }
    return pairs.isEmpty ? route : route + "?" + pairs.joined(separator: "&")
}

private func value(after flag: String, in arguments: [String]) -> String? {
    guard let marker = arguments.firstIndex(of: flag),
          arguments.indices.contains(marker + 1)
    else {
        return nil
    }
    return arguments[marker + 1]
}

private func runPreviousNotifier(arguments: [String]) {
    guard let marker = arguments.firstIndex(of: "--previous-notify"),
          arguments.indices.contains(marker + 1),
          let data = arguments[marker + 1].data(using: .utf8),
          let command = try? JSONSerialization.jsonObject(with: data) as? [String],
          let executable = command.first
    else {
        return
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = Array(command.dropFirst()) + arguments.suffix(from: marker + 2)
    try? process.run()
    process.waitUntilExit()
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--install-config" {
    let configURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".codex/config.toml")
    do {
        let current = try String(contentsOf: configURL, encoding: .utf8)
        let triggerPath = URL(fileURLWithPath: CommandLine.arguments[0])
            .standardizedFileURL.path
        let updated = try CodexNotifyInstaller.install(
            in: current,
            triggerPath: triggerPath
        )
        if updated != current {
            let backupURL = configURL.appendingPathExtension("codex-halo-backup")
            try current.write(to: backupURL, atomically: true, encoding: .utf8)
            try updated.write(to: configURL, atomically: true, encoding: .utf8)
            print("Installed Codex Halo notifier; backup: \(backupURL.path)")
        } else {
            print("Codex Halo notifier is already installed")
        }
        exit(EXIT_SUCCESS)
    } catch {
        FileHandle.standardError.write(Data("Install failed: \(error)\n".utf8))
        exit(EXIT_FAILURE)
    }
}

if arguments.first == "--install-claude-config" {
    let settingsURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/settings.json")
    do {
        let current = try Data(contentsOf: settingsURL)
        let hookPath = URL(fileURLWithPath: CommandLine.arguments[0])
            .standardizedFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/claude-halo-hook.sh")
            .path
        let updated = try ClaudeHookInstaller.install(in: current, hookPath: hookPath)
        if updated != current {
            let backupURL = settingsURL.appendingPathExtension(
                "codex-halo-backup"
            )
            try current.write(to: backupURL, options: .atomic)
            try updated.write(to: settingsURL, options: .atomic)
            print("Installed Claude halo hook; backup: \(backupURL.path)")
        } else {
            print("Claude halo hook is already installed")
        }
        exit(EXIT_SUCCESS)
    } catch {
        FileHandle.standardError.write(
            Data("Claude hook install failed: \(error)\n".utf8)
        )
        exit(EXIT_FAILURE)
    }
}

if let source = value(after: "--dismiss", in: arguments) {
    exit(post(path: path("/halo/dismiss", query: [("source", source)])) ? EXIT_SUCCESS : EXIT_FAILURE)
}

let requestedApplication = value(after: "--app", in: arguments)
if requestedApplication != nil || CodexNotification.isTurnCompletion(arguments: arguments) {
    _ = post(path: path("/halo", query: [
        ("app", requestedApplication ?? "com.openai.codex"),
        ("source", value(after: "--source", in: arguments)),
        ("label", value(after: "--label", in: arguments)),
        ("event", value(after: "--event", in: arguments)),
        ("color", value(after: "--color", in: arguments)),
    ]))
}
runPreviousNotifier(arguments: arguments)
