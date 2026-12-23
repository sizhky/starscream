import XCTest
@testable import StarscreamCore

final class SessionTests: XCTestCase {
    private func says(_ text: String, _ stop: String, _ more: Row = [:]) -> Row {
        let message: Row = ["id": "m", "model": "opus", "stop_reason": stop, "content": [["type": "text", "text": text]]]
        return (["type": "assistant", "entrypoint": "cli", "message": message] as Row).merging(more) { $1 }
    }
    private let ask: Row = ["type": "user", "message": ["content": "q"]]

    func testAReplyCountsOnlyWhenItEndsTheSession() {
        XCTAssertNil(Sessions.lastReply([ask, says("Let me look.", "tool_use")]))
        XCTAssertNil(Sessions.lastReply([ask, says("Done.", "end_turn"), ask]))
        XCTAssertEqual(Sessions.lastReply([ask, says("One.", "end_turn"), says("Two.", "end_turn")]),
                       Found(title: "q", question: "q", answer: "One.\n\nTwo.", model: "opus", entrypoint: "cli"))
        XCTAssertEqual(Sessions.lastReply([ask, says("API Error: 429", "stop_sequence", ["isApiErrorMessage": true])])?.failed, true)
        XCTAssertNil(Sessions.prompt(["type": "user", "message": ["content": "<command-name>/clear"]]))
        XCTAssertNil(Sessions.prompt(["type": "user", "message": ["content": [["type": "tool_result"]]]]))
    }

    func testTheTerminalSettlesAnAskWithAResultAfterIt() {
        let use: Row = ["type": "tool_use", "id": "t", "name": "Bash", "input": ["command": "ls"]]
        let call: Row = ["type": "assistant", "message": ["content": [use]]]
        let result: Row = ["type": "user", "timestamp": "1970-01-01T00:01:40.500Z", "message": ["content": [["type": "tool_result", "tool_use_id": "t"]]]]
        func settled(_ rows: [Row], _ at: Double) -> Bool {
            Sessions.settled(rows, tool: "Bash", input: ["command": "ls"], since: Date(timeIntervalSince1970: at))
        }
        XCTAssertFalse(settled([call], 90))
        XCTAssertTrue(settled([call, result], 90))
        XCTAssertFalse(settled([call, result], 110))
    }

    func testACodexSessionEndsWithAFinalAnswer() {
        func says(_ role: String, _ text: String, _ phase: String = "") -> Row {
            let payload: Row = ["type": "message", "role": role, "phase": phase, "content": [["type": "input_text", "text": text]]]
            return ["type": "response_item", "payload": payload]
        }
        let rows: [Row] = [["type": "session_meta", "payload": ["originator": "codex-tui", "source": "vscode"]],
                           ["type": "turn_context", "payload": ["model": "sol"]],
                           says("user", "<environment_context>"), says("user", "q"), says("assistant", "Looking.", "commentary")]
        XCTAssertEqual(Sessions.codex(rows), Found(title: "q", question: "q", model: "sol", entrypoint: "codex-tui"))
        XCTAssertEqual(Sessions.codex(rows + [says("assistant", "Done.", "final_answer")])?.answer, "Done.")
    }
}
