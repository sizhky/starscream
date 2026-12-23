import AppKit
import StarscreamCore

signal(SIGPIPE, SIG_IGN)

let support = ProcessInfo.processInfo.environment["STARSCREAM_HOME"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Starscream")
let web = ProcessInfo.processInfo.environment["STARSCREAM_WEB"].map { URL(fileURLWithPath: $0) }
    ?? Bundle.main.resourceURL!.appendingPathComponent("web")
let desk = Desk(folder: support, web: web)

// `Starscream --serve` runs the desk without its panels, for tests: STARSCREAM_PORT, STARSCREAM_HOME and STARSCREAM_TOKEN keep it apart.
if CommandLine.arguments.contains("--serve") {
    do { try desk.start() } catch { fatalError(error.localizedDescription) }
    print("Starscream serves \(desk.address)")
    dispatchMain()
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { NSApplication.shared.run() }
}
