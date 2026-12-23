import Foundation

/// A failure whose text is for the user, with the HTTP status that carries it to the page.
struct Refusal: Error, Equatable {
    let status: Int, text: String
    init(_ text: String, _ status: Int = 409) { (self.status, self.text) = (status, text) }
}

enum Shell {
    private static let rex = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS").path

    private static func find(_ program: String) -> String? {
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":") + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", rex]
        return path.lazy.filter { !$0.isEmpty }.map { "\($0)/\(program)" }.first(where: FileManager.default.isExecutableFile)
    }

    /// The output of one tmux, rex, ps or open command. It fails when the command does.
    static func run(_ program: String, _ arguments: [String], _ text: String?) throws -> String {
        guard let found = find(program) else { throw Refusal("\(program) is not installed") }
        let process = Process(), out = Pipe(), err = Pipe(), input = Pipe()
        process.executableURL = URL(fileURLWithPath: found)
        process.arguments = arguments
        // An app that was itself started in a pane must not talk to that pane's server.
        var env = ProcessInfo.processInfo.environment.filter { !["TMUX", "TMUX_PANE", "REX_BLOCK"].contains($0.key) }
        // Finder starts an app without a locale. tmux then prints "_" for each character outside ASCII, also for the prompt sign.
        env["LC_ALL"] = "en_US.UTF-8"
        process.environment = env
        process.standardOutput = out
        process.standardError = err
        process.standardInput = text == nil ? FileHandle.nullDevice : input
        do { try process.run() } catch { throw Refusal("\(program) did not start") }

        var output = Data(), errors = Data()
        let done = DispatchGroup(), queue = DispatchQueue.global(qos: .userInitiated)
        queue.async(group: done) { output = out.fileHandleForReading.readDataToEndOfFile() }
        queue.async(group: done) { errors = err.fileHandleForReading.readDataToEndOfFile() }
        if let text {
            queue.async {
                try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8))
                try? input.fileHandleForWriting.close()
            }
        }
        guard done.wait(timeout: .now() + 5) == .success else {
            process.terminate()
            throw Refusal("\(program) did not answer")
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Refusal(String(decoding: errors, as: UTF8.self).trimmed.lines.last { !$0.isEmpty } ?? "\(program) failed")
        }
        return String(decoding: output, as: UTF8.self)
    }
}
