/// One halo that waits for the user.
/// `source` names the job that finished, such as a tmux pane ID (`%12`).
/// A halo without a source stands for the whole application.
public struct PendingHalo: Equatable, Sendable {
    public let bundleIdentifier: String
    public let source: String?
    public var label: String?

    public init(bundleIdentifier: String, source: String? = nil, label: String? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.source = source
        self.label = label
    }

    public var key: String { source ?? bundleIdentifier }
}

public struct PendingHalos {
    public private(set) var halos: [PendingHalo] = []
    private var currentIndex = 0

    public init() {}

    public var isEmpty: Bool { halos.isEmpty }
    public var current: PendingHalo? {
        guard !halos.isEmpty else { return nil }
        return halos[currentIndex]
    }

    /// Adds the halo, or replaces the label of the halo with the same key.
    public mutating func add(_ halo: PendingHalo) {
        if let index = halos.firstIndex(where: { $0.key == halo.key }) {
            halos[index].label = halo.label
        } else {
            halos.append(halo)
        }
    }

    @discardableResult
    public mutating func removeAll(where shouldRemove: (PendingHalo) -> Bool) -> Bool {
        let removedBeforeCurrent = halos.prefix(currentIndex).filter(shouldRemove).count
        let countBefore = halos.count
        halos.removeAll(where: shouldRemove)
        currentIndex -= removedBeforeCurrent
        if currentIndex >= halos.count {
            currentIndex = 0
        }
        return halos.count != countBefore
    }

    public mutating func advance() {
        guard !halos.isEmpty else { return }
        currentIndex = (currentIndex + 1) % halos.count
    }
}
