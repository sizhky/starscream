import AppKit

struct HaloApplication: Codable, Hashable {
    let name: String
    let bundleIdentifier: String
    let colorComponents: [Double]

    var color: NSColor {
        guard colorComponents.count == 4 else { return .systemGreen }
        return NSColor(
            calibratedRed: colorComponents[0],
            green: colorComponents[1],
            blue: colorComponents[2],
            alpha: colorComponents[3]
        )
    }

    func withColor(_ color: NSColor) -> HaloApplication {
        let rgb = color.usingColorSpace(.deviceRGB) ?? .systemGreen
        return HaloApplication(
            name: name,
            bundleIdentifier: bundleIdentifier,
            colorComponents: [
                rgb.redComponent,
                rgb.greenComponent,
                rgb.blueComponent,
                rgb.alphaComponent,
            ]
        )
    }
}

@MainActor
final class HaloPreferences {
    private enum Key {
        static let enabled = "halo.enabled"
        static let duration = "halo.duration"
        static let applications = "halo.applications"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.enabled: true,
            Key.duration: 3.0,
        ])
    }

    var enabled: Bool {
        get { defaults.bool(forKey: Key.enabled) }
        set { defaults.set(newValue, forKey: Key.enabled) }
    }

    var duration: TimeInterval {
        get { defaults.double(forKey: Key.duration) }
        set { defaults.set(newValue, forKey: Key.duration) }
    }

    var applications: [HaloApplication] {
        get {
            guard let data = defaults.data(forKey: Key.applications),
                  let stored = try? JSONDecoder().decode([HaloApplication].self, from: data)
            else {
                return [
                    HaloApplication(
                        name: "Codex",
                        bundleIdentifier: "com.openai.codex",
                        colorComponents: [0.18, 1.0, 0.38, 1.0]
                    ),
                    HaloApplication(
                        name: "Claude",
                        bundleIdentifier: "com.anthropic.claudefordesktop",
                        colorComponents: [0.85, 0.36, 0.20, 1.0]
                    ),
                ]
            }
            return stored
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.applications)
        }
    }

    func application(bundleIdentifier: String) -> HaloApplication? {
        applications.first { $0.bundleIdentifier == bundleIdentifier }
    }
}
