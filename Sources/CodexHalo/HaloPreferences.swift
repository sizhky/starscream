import Foundation

@MainActor
final class HaloPreferences {
    private enum Key {
        static let enabled = "halo.enabled"
        static let duration = "halo.duration"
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
}
