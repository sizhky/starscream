import Testing
@testable import CodexHaloCore

@Test func recognizesCodexCompletionPayload() {
    #expect(CodexNotification.isTurnCompletion(arguments: [
        #"{"type":"agent-turn-complete","turn-id":"123"}"#,
    ]))
    #expect(CodexNotification.isTurnCompletion(arguments: [
        #"{"type":"turn.completed"}"#,
    ]))
}

@Test func rejectsOtherCodexEvents() {
    #expect(!CodexNotification.isTurnCompletion(arguments: [
        #"{"type":"approval-requested"}"#,
    ]))
}
