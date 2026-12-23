import XCTest
@testable import StarscreamCore

final class TerminalTests: XCTestCase {
    func testOnlyAnEmptyPromptIsFree() {
        XCTAssertEqual(Terminals.typed("\u{1b}[1m›\u{1b}[0m \u{1b}[2mAsk Codex\u{1b}[0m").trimmed, "›")
        XCTAssertEqual(Terminals.typed("❯\u{a0}half\u{1b}[3Ca draft"), "❯ half   a draft")
        XCTAssertTrue(Terminals.promptFree("❯ old question\r\n⏺ answer\r\n───\r\n❯\u{a0}          (  )\r\n───"))
        for shown in ["❯\u{a0}half a draft", " ❯ 1. Yes\n   2. No", "$ ls"] { XCTAssertFalse(Terminals.promptFree(shown), shown) }
        XCTAssertEqual(Terminals.imagesAtPrompt("❯ old [Image #1]\n⏺ ok\n❯\u{a0}see [Image #2] and\n  [Image #3]"), 2)
    }

    func testAPlaceNamesATerminalAndNothingElse() throws {
        XCTAssertEqual(try Terminals.split("rex:block:01a2ff").target, "block:01a2ff")
        for place in ["tmux:-S/tmp/x", "tmux:%1\n", "", "app:x;y"] { XCTAssertThrowsError(try Terminals.split(place), place) }
        XCTAssertEqual(Terminals.clean(" a\r\nb\u{1b}[201~\u{3} "), "a\nb[201~")
        XCTAssertEqual(Terminals.squash("**Done.** Ran `a b`"), Terminals.squash("Done.  Ran a\n  b"))
    }

    func testAReplyIsTypedOnlyAtAFreePromptOfTheSameAgent() throws {
        var sent: [String] = [], front = "zsh", shown = "❯\u{a0}"
        var terminals = Terminals()
        terminals.pause = { _ in }
        terminals.command = { _, arguments, text in
            if ["load-buffer", "send-keys"].contains(arguments[0]) { sent.append(text ?? arguments[0]) }
            return ["display-message": front, "capture-pane": shown][arguments[0]] ?? ""
        }
        for (program, screen) in [("zsh", "❯\u{a0}"), ("claude", "❯\u{a0}half a draft"), ("claude", " ❯ 1. Yes")] {
            (front, shown) = (program, screen)
            XCTAssertThrowsError(try terminals.reply(at: "tmux:%1", tool: "claude-code", text: "hi"))
        }
        XCTAssertEqual(sent, [])
        (front, shown) = ("claude", "❯\u{a0}")
        try terminals.reply(at: "tmux:%1", tool: "claude-code", text: "see [Image: /w/a.png] here")
        XCTAssertEqual(sent, ["see ", "/w/a.png", " here", "send-keys"])
    }
}
