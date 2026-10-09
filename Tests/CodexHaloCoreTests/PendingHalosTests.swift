import Testing
@testable import CodexHaloCore

@Test func cyclesEachPendingApplicationOnce() {
    var pending = PendingHalos()
    pending.add(PendingHalo(bundleIdentifier: "codex"))
    pending.add(PendingHalo(bundleIdentifier: "claude"))
    pending.add(PendingHalo(bundleIdentifier: "codex"))
    #expect(pending.halos.map(\.key) == ["codex", "claude"])
    #expect(pending.current?.key == "codex")
    pending.advance()
    #expect(pending.current?.key == "claude")
    pending.advance()
    #expect(pending.current?.key == "codex")
}

@Test func clearingOneApplicationKeepsTheOtherPending() {
    var pending = PendingHalos()
    pending.add(PendingHalo(bundleIdentifier: "codex"))
    pending.add(PendingHalo(bundleIdentifier: "claude"))
    let removed = pending.removeAll { $0.key == "codex" }
    #expect(removed)
    #expect(pending.current?.key == "claude")
    #expect(!pending.isEmpty)
}

@Test func keepsOneHaloPerSourceInTheSameApplication() {
    var pending = PendingHalos()
    pending.add(PendingHalo(bundleIdentifier: "iterm", source: "%1", label: "a"))
    pending.add(PendingHalo(bundleIdentifier: "iterm", source: "%2", label: "b"))
    pending.add(PendingHalo(bundleIdentifier: "iterm", source: "%1", label: "c"))
    #expect(pending.halos.map(\.key) == ["%1", "%2"])
    #expect(pending.current?.label == "c")
}

@Test func applicationInteractionLeavesSourcedHalosPending() {
    var pending = PendingHalos()
    pending.add(PendingHalo(bundleIdentifier: "iterm", source: "%1"))
    pending.add(PendingHalo(bundleIdentifier: "iterm"))
    pending.removeAll { $0.bundleIdentifier == "iterm" && $0.source == nil }
    #expect(pending.halos.map(\.key) == ["%1"])
}

@Test func removingHalosBeforeCurrentKeepsCurrent() {
    var pending = PendingHalos()
    ["a", "b", "c"].forEach { pending.add(PendingHalo(bundleIdentifier: $0)) }
    pending.advance()
    pending.advance()
    pending.removeAll { $0.key == "a" }
    #expect(pending.current?.key == "c")
    pending.removeAll { $0.key == "c" }
    #expect(pending.current?.key == "b")
}
