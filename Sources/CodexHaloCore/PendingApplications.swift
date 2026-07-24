public struct PendingApplications {
    public private(set) var bundleIdentifiers: [String] = []
    private var currentIndex = 0

    public init() {}

    public var isEmpty: Bool { bundleIdentifiers.isEmpty }
    public var current: String? {
        guard !bundleIdentifiers.isEmpty else { return nil }
        return bundleIdentifiers[currentIndex]
    }

    public mutating func add(_ bundleIdentifier: String) {
        guard !bundleIdentifiers.contains(bundleIdentifier) else { return }
        bundleIdentifiers.append(bundleIdentifier)
    }

    @discardableResult
    public mutating func remove(_ bundleIdentifier: String) -> Bool {
        guard let removedIndex = bundleIdentifiers.firstIndex(
            of: bundleIdentifier
        ) else {
            return false
        }
        bundleIdentifiers.remove(at: removedIndex)
        if removedIndex < currentIndex {
            currentIndex -= 1
        }
        if currentIndex >= bundleIdentifiers.count {
            currentIndex = 0
        }
        return true
    }

    public mutating func advance() {
        guard !bundleIdentifiers.isEmpty else { return }
        currentIndex = (currentIndex + 1) % bundleIdentifiers.count
    }
}
