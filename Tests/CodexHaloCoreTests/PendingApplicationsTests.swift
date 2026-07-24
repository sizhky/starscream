import Testing
@testable import CodexHaloCore

@Test func cyclesEachPendingApplicationOnce() {
    var pending = PendingApplications()
    pending.add("codex")
    pending.add("claude")
    pending.add("codex")
    #expect(pending.bundleIdentifiers == ["codex", "claude"])
    #expect(pending.current == "codex")
    pending.advance()
    #expect(pending.current == "claude")
    pending.advance()
    #expect(pending.current == "codex")
}

@Test func clearingOneApplicationKeepsTheOtherPending() {
    var pending = PendingApplications()
    pending.add("codex")
    pending.add("claude")
    let removed = pending.remove("codex")
    #expect(removed)
    #expect(pending.current == "claude")
    #expect(!pending.isEmpty)
}
