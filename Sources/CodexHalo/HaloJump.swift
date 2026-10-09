import AppKit
import CodexHaloCore

/// Brings the job behind a halo to the front.
/// A tmux pane: move the tmux client to the pane, then select the iTerm
/// window that shows that client. Activating a window makes macOS switch to
/// its desktop, so no Spaces API is needed.
@MainActor
enum HaloJump {
    static func go(to halo: PendingHalo) {
        guard let pane = halo.source, pane.hasPrefix("%"), let tmux = tmuxPath,
              let session = run(tmux, ["display", "-p", "-t", pane, "#{session_name}"]),
              let listing = run(tmux, ["list-clients", "-F", TmuxClients.listFormat]),
              let tty = TmuxClients.choose(listing: listing, session: session)
        else {
            activate(bundleIdentifier: halo.bundleIdentifier)
            return
        }
        _ = run(tmux, ["switch-client", "-c", tty, "-t", pane])
        _ = run(tmux, ["select-window", "-t", pane])
        _ = run(tmux, ["select-pane", "-t", pane])
        if !selectITermWindow(tty: tty) {
            activate(bundleIdentifier: halo.bundleIdentifier)
        }
    }

    private static func activate(bundleIdentifier: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .first?.activate()
    }

    private static func selectITermWindow(tty: String) -> Bool {
        let source = """
        tell application id "com.googlecode.iterm2"
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if tty of s is "\(tty)" then
                            select w
                            tell t to select
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end repeat
        end tell
        return false
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil && result?.booleanValue == true
    }

    private static let tmuxPath = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    private static func run(_ executable: String, _ arguments: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
