import AppKit
import ServiceManagement
import StarscreamCore
import SwiftUI

/// How the cards look (web/desk.ts, LOOKS). The page draws each look; the glass also needs AppKit.
enum Look: String, CaseIterable, Identifiable {
    case cockpit, conversation, bento, glass
    var id: String { rawValue }
}

/// What the user chose, and what the settings window shows about this Mac.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private static let lookKey = "look", frostKey = "frost", heightKey = "closedHeight", monitorsKey = "monitors"

    // Each reads its stored value here and not in init: an assignment there runs didSet, which asks for `shared` while it is still being made.
    @Published var look = UserDefaults.standard.string(forKey: lookKey).flatMap(Look.init) ?? .cockpit {
        didSet {
            UserDefaults.standard.set(look.rawValue, forKey: Self.lookKey)
            Panels.shared.tellLook()
        }
    }
    /// How much a glass card hides what lies behind it, from 0 to 1 (Glass.swift, veil).
    @Published var frost = UserDefaults.standard.object(forKey: frostKey) as? Double ?? 0.4 {
        didSet {
            UserDefaults.standard.set(frost, forKey: Self.frostKey)
            Panels.shared.refrost()
        }
    }
    /// The height of a closed card as a share of the screen height (web/desk.ts, SHARE and shareOf).
    @Published var closedHeight = UserDefaults.standard.object(forKey: heightKey) as? Double ?? 1.0 / 6 {
        didSet {
            UserDefaults.standard.set(closedHeight, forKey: Self.heightKey)
            Panels.shared.tellHeight()
        }
    }
    /// The chosen monitors' ids. Nil means all of them, also one that is connected later.
    @Published var chosen = UserDefaults.standard.stringArray(forKey: monitorsKey) {
        didSet {
            UserDefaults.standard.set(chosen, forKey: Self.monitorsKey)
            Panels.shared.place()
        }
    }
    @Published private(set) var monitors: [(id: String, name: String)] = []
    @Published private(set) var connected: [Client: Bool] = [:]
    @Published private(set) var startsAtLogin = false
    @Published var problem: String?

    private init() {}

    func refresh() {
        monitors = Panels.monitors.map { ($0.id, $0.screen.localizedName) }
        connected = Dictionary(uniqueKeysWithValues: Client.allCases.map { ($0, $0.isConnected) })
        startsAtLogin = SMAppService.mainApp.status == .enabled
    }

    func connect(_ client: Client) {
        do { try client.connect() } catch { problem = error.localizedDescription }
        refresh()
    }

    func startAtLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { problem = error.localizedDescription }
        refresh()
    }
}

/// A tool whose hooks we install (Resources/connect-hooks.sh). Its desktop app uses the same hooks. Sutragana needs none.
enum Client: String, CaseIterable, Identifiable {
    case claude, codex
    var id: String { rawValue }
    var name: String { self == .claude ? "Claude Code and Claude desktop" : "Codex and Codex desktop" }

    private func script(_ action: String) throws -> (ok: Bool, words: String) {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [Bundle.main.resourceURL!.appendingPathComponent("connect-hooks.sh").path, rawValue, action]
        process.standardOutput = out
        process.standardError = out
        try process.run()
        let words = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus == 0, words.trimmed)
    }

    var isConnected: Bool { (try? script("status").ok) == true }

    func connect() throws {
        let done = try script("connect")
        if !done.ok { throw NSError(domain: "Starscream", code: 1, userInfo: [NSLocalizedDescriptionKey: done.words]) }
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        Form {
            if let problem = preferences.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            Section {
                Picker("Look", selection: $preferences.look) {
                    ForEach(Look.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                if preferences.look == .glass {
                    Slider(value: $preferences.frost, in: 0...1) { Text("Frost") } minimumValueLabel: { Text("Clear") } maximumValueLabel: { Text("Solid") }
                }
                Slider(value: $preferences.closedHeight, in: 0.08...0.4) { Text("Closed card height") } minimumValueLabel: { Text("Short") } maximumValueLabel: { Text("Tall") }
            } header: { Text("Cards") } footer: {
                Text("Three test cards are on the screen edge while this window is open. Clear one to see the next of seven kinds. They reach no app. Open this window again to start over.")
            }
            Section("Monitors") {
                Toggle("All monitors", isOn: Binding(
                    get: { preferences.chosen == nil },
                    set: { preferences.chosen = $0 ? nil : preferences.monitors.map(\.id) }
                ))
                ForEach(preferences.monitors, id: \.id) { monitor in
                    Toggle(monitor.name, isOn: Binding(
                        get: { Panels.shown(preferences.chosen, connected: preferences.monitors.map(\.id)).contains(monitor.id) },
                        set: { _ in preferences.chosen = Panels.toggled(monitor.id, preferences.chosen, connected: preferences.monitors.map(\.id)) }
                    ))
                    .disabled(preferences.chosen == nil)
                }
            }
            Section {
                ForEach(Client.allCases) { client in
                    LabeledContent(client.name) {
                        if preferences.connected[client] == true {
                            Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button("Connect") { preferences.connect(client) }
                        }
                    }
                }
                LabeledContent("Sutragana") { Text("Connects by itself").foregroundStyle(.secondary) }
            } header: { Text("Apps") } footer: {
                Text("Connect adds a hook to the app's own settings and keeps a backup beside the file. Sessions that are already open may need a restart.")
            }
            Section {
                Toggle("Start at login", isOn: Binding(get: { preferences.startsAtLogin }, set: preferences.startAtLogin))
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}
