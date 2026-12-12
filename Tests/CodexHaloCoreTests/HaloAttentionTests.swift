import Testing
@testable import CodexHaloCore

@Test func readsEventKindWithCompletionAsDefault() {
    #expect(HaloEventKind(query: "input_needed") == .inputNeeded)
    #expect(HaloEventKind(query: nil) == .completed)
    #expect(HaloEventKind(query: "bogus") == .completed)
}

@Test func progressNeverShowsAndLockDefersEverything() {
    var activity = HaloActivity()
    #expect(HaloAttention.decide(.progress, activity) == .drop)
    activity.screenLocked = true
    #expect(HaloAttention.decide(.failed, activity) == .deferred)
}

@Test func completionYieldsToFocusAndTypingButUrgentDoesNot() {
    var activity = HaloActivity()
    activity.targetFrontmost = true
    #expect(HaloAttention.decide(.completed, activity) == .drop)
    #expect(HaloAttention.decide(.inputNeeded, activity) == .show(sound: true))
    activity = HaloActivity()
    activity.secondsSinceKeyDown = 1
    #expect(HaloAttention.decide(.completed, activity) == .deferred)
    #expect(HaloAttention.decide(.failed, activity) == .show(sound: true))
}

@Test func meetingsAwayMuteAndGroupedCompletionsAreSilent() {
    var activity = HaloActivity()
    activity.microphoneInUse = true
    #expect(HaloAttention.decide(.failed, activity) == .show(sound: false))
    activity = HaloActivity()
    activity.secondsSinceInput = 600
    #expect(HaloAttention.decide(.inputNeeded, activity) == .show(sound: false))
    activity = HaloActivity()
    activity.muted = true
    #expect(HaloAttention.decide(.inputNeeded, activity) == .show(sound: false))
    activity = HaloActivity()
    activity.secondsSinceCompletionSound = 10
    #expect(HaloAttention.decide(.completed, activity) == .show(sound: false))
    #expect(HaloAttention.decide(.failed, activity) == .show(sound: true))
}
