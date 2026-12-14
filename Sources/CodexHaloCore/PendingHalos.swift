/// One halo that waits for the user.
/// `source` names the job that finished, such as a tmux pane ID (`%12`).
/// A halo without a source stands for the whole application.
public struct PendingHalo: Equatable, Sendable {
    public let bundleIdentifier: String
    public let source: String?
    public var label: String?
    public var kind: HaloEventKind
    /// A `#rrggbb` hex that overrides the application colour, such as the answering model's colour.
    public var color: String?

    public init(
        bundleIdentifier: String,
        source: String? = nil,
        label: String? = nil,
        kind: HaloEventKind = .completed,
        color: String? = nil
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.source = source
        self.label = label
        self.kind = kind
        self.color = color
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

    /// Adds the halo, or replaces the label, kind and colour of the halo with the same key,
    /// because the latest event is the job's current state.
    /// An urgent halo goes after the other urgent halos and becomes current.
    /// Returns false for a duplicate of a pending halo.
    @discardableResult
    public mutating func add(_ halo: PendingHalo) -> Bool {
        if let index = halos.firstIndex(where: { $0.key == halo.key }) {
            guard halos[index] != halo else { return false }
            halos[index] = halo
            return true
        }
        let index = halo.kind.isUrgent
            ? halos.firstIndex(where: { !$0.kind.isUrgent }) ?? halos.count
            : halos.count
        halos.insert(halo, at: index)
        if halo.kind.isUrgent { currentIndex = index }
        return true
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
