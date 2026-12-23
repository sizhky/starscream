import XCTest
@testable import StarscreamCore

final class DeskTests: XCTestCase {
    private var home: URL!, desk: Desk!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude/projects/-w"), withIntermediateDirectories: true)
        desk = open()
    }

    private func open() -> Desk {
        let desk = Desk(folder: home.appendingPathComponent("desk"), web: home, home: home, env: ["STARSCREAM_TOKEN": "secret"], port: 1)
        desk.terminals.pause = { _ in }
        return desk
    }

    private func session(_ name: String, _ rows: [(String, String, String?)], entrypoint: String = "cli") throws {
        let lines = rows.map { kind, text, stop -> String in
            let message: Row = ["id": text, "model": "claude-opus-5-6", "stop_reason": stop ?? NSNull(), "content": [["type": "text", "text": text]]]
            return String(decoding: JSON.data(["type": kind, "entrypoint": entrypoint, "message": message] as Row), as: UTF8.self)
        }
        try lines.joined(separator: "\n").write(to: home.appendingPathComponent(".claude/projects/-w/\(name).jsonl"), atomically: true, encoding: .utf8)
    }

    private let done: [(String, String, String?)] = [("user", "why?", nil), ("assistant", "Because.", "end_turn")]
    private let looking: [(String, String, String?)] = [("user", "q", nil), ("assistant", "Let me look.", "tool_use")]

    private func body(_ row: Row) -> Row { (["tool": "claude-code", "session": "s1", "project": "/code/game"] as Row).merging(row) { $1 } }
    private func event(_ row: Row = [:]) -> Event { Event(body(row))! }

    private func call(_ method: String, _ target: String, _ body: Row? = nil, token: String? = "secret", _ more: [String: String] = [:]) -> (status: Int, body: Row) {
        var headers = ["host": "127.0.0.1:1"].merging(more) { $1 }
        headers["x-starscream-token"] = token
        let answer = desk.answer(Request(method, target, headers, body.map { JSON.data($0) } ?? Data()))
        return (answer.status, JSON.row(answer.body) ?? [:])
    }

    func testACardShowsUntilItsSessionGoesOn() throws {
        try session("s1", done)
        desk.remember(event())
        desk.remember(event(["place": "tmux:%1"]))
        let cards = desk.cards()
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(["project", "question", "answer", "event"].map { cards[0].text($0) }, ["game", "why?", "Because.", "completed"])
        XCTAssertEqual(cards[0]["can"] as? [String], ["open", "reply"])
        XCTAssertFalse(try String(contentsOf: home.appendingPathComponent("desk/desk.json"), encoding: .utf8).contains("Because."))
        XCTAssertEqual(open().cards().count, 1, "a restart keeps the desk")
        try session("s1", done + [("user", "and then?", nil)])
        XCTAssertEqual(desk.cards().count, 0)
    }

    func testHeadlessAndMissingSessionsHaveNoCard() throws {
        try session("headless", done, entrypoint: "sdk-cli")
        try session("app", done, entrypoint: "claude-desktop")
        for name in ["headless", "missing", "../../etc", "app"] { desk.remember(event(["session": name])) }
        XCTAssertEqual(desk.cards().map { $0.text("tool") }, ["claude-desktop"])
        let at = desk.cards()[0].text("at")
        XCTAssertEqual(call("DELETE", "/desk?tool=claude-desktop&session=app&at=0").status, 200)
        XCTAssertEqual(desk.cards().count, 1, "another reply of the session stays")
        XCTAssertEqual(call("DELETE", "/desk?tool=claude-desktop&session=app&at=\(at)").status, 200)
        XCTAssertEqual(desk.cards().count, 0)
    }

    private func asking(_ row: Row = [:], then act: (Row) -> Void) -> Row? {
        var output: Row?
        let ended = expectation(description: "the hook ends")
        let ask = Ask(body((["name": "Bash", "input": ["command": "ls"]] as Row).merging(row) { $1 }))!
        Thread { output = self.desk.ask(ask, gone: { false }); ended.fulfill() }.start()
        var card: Row?
        for _ in 0..<200 where card == nil {
            usleep(10_000)
            card = desk.cards().first { $0["ask"] != nil }
        }
        if let card { act(card) }
        wait(for: [ended], timeout: 5)
        return output
    }

    private func decide(_ card: Row, _ made: Row, token: String? = "secret") -> Int {
        call("POST", "/desk/decide", (["id": card.row("ask").text("id")] as Row).merging(made) { $1 }, token: token).status
    }

    func testOneDecisionAnswersOneAsk() throws {
        try session("s1", looking)
        let output = asking { card in
            XCTAssertTrue(card.row("ask").text("text").contains("ls"))
            XCTAssertEqual(decide(card, ["choice": "allow"], token: nil), 403)
            XCTAssertEqual(decide(card, ["choice": "allow", "answers": Row()]), 400)
            XCTAssertEqual(decide(card, ["choice": "allow"]), 200)
            XCTAssertEqual(decide(card, ["choice": "allow"]), 409)
        }
        XCTAssertEqual(output?.row("hookSpecificOutput").row("decision").text("behavior"), "allow")
        let answered = asking(["name": "AskUserQuestion", "input": ["questions": [["question": "Which?"]]]]) { card in
            XCTAssertEqual(card.row("ask").rows("questions").count, 1)
            XCTAssertEqual(decide(card, ["choice": "allow", "answers": ["Which?": "A"]]), 200)
        }
        XCTAssertEqual(answered?.row("hookSpecificOutput").row("decision").row("updatedInput").row("answers").text("Which?"), "A")
    }

    func testAnAskEndsWithoutAnOpinionWhenTheToolTakesItBack() throws {
        try session("s1", looking)
        XCTAssertNil(asking { XCTAssertEqual(decide($0, ["choice": "elsewhere"]), 200) })
        XCTAssertNil(asking(["pid": 99_999_999]) { _ in })
        XCTAssertEqual(desk.cards().count, 0)
    }

    func testAnotherSiteReachesNothing() {
        XCTAssertEqual(call("GET", "/health", token: nil).status, 200)
        XCTAssertEqual(call("GET", "/desk", token: nil).status, 403)
        XCTAssertEqual(call("GET", "/health", nil, ["host": "evil.example:1"]).status, 403)
        XCTAssertEqual(call("POST", "/desk", ["tool": "codex", "session": "s"], ["origin": "https://evil.example"]).status, 403)
        XCTAssertEqual(call("GET", "/../desk/desk.json", token: nil).status, 404)
    }

    func testASutraganaCardComesFromSutraganaAndStaysWhileItRestarts() throws {
        var up = true, asked: [String] = []
        desk.sutragana.send = { request, _ in
            asked.append(request.url!.path)
            let card: Row = ["title": "Build", "question": "q", "answer": "a", "provider": "claude", "model": "opus", "event": "completed"]
            return up ? (200, "application/json", JSON.data(["cards": [card]])) : nil
        }
        desk.remember(event(["tool": "sutragana", "session": "c1", "project": "p1", "turn": "t1"]))
        XCTAssertEqual(desk.cards()[0].text("colour").count, 7, "a canvas card has its model's colour")
        XCTAssertEqual(desk.cards().map { $0.text("title") }, ["Build"])
        up = false
        desk.remember(event())
        XCTAssertEqual(desk.cards().map { $0.text("title") }, ["Build"])
        up = true
        var opened = ""
        desk.terminals.command = { _, arguments, _ in opened = arguments.last ?? ""; return "" }
        let named: Row = ["tool": "sutragana", "session": "c1", "at": desk.cards()[0].text("at")]
        XCTAssertEqual(call("POST", "/desk/open", named).status, 200)
        XCTAssertEqual(opened, "sutragana://canvas/c1?project=p1&turn=t1")
        XCTAssertEqual(call("POST", "/desk/reply", named.merging(["text": "more"]) { $1 }).status, 200)
        XCTAssertEqual(asked.last, "/message/stream")
        XCTAssertEqual(call("POST", "/desk/reply", named.merging(["text": "more", "at": "0"]) { $1 }).status, 409)
    }

    func testATodoOfACanvasCardGoesToSutragana() {
        var sent: [String] = []
        desk.sutragana.send = { request, _ in
            sent.append("\(request.httpMethod!) \(request.url!.absoluteString) \(request.value(forHTTPHeaderField: "X-Sutragana-Project")!)")
            return (200, "application/json", Data("{}".utf8))
        }
        desk.remember(event(["tool": "sutragana", "session": "c1", "project": "p1", "turn": "t1", "url": "http://127.0.0.1:2399"]))
        let own = ["host": "127.0.0.1:1", "x-starscream-token": "secret", "x-sutragana-project": "p1"]
        XCTAssertEqual(desk.answer(Request("POST", "/canvases/c1/todos/done", own, Data("{}".utf8))).status, 200)
        XCTAssertEqual(desk.answer(Request("GET", "/canvases/c1/todos/transitions?id=t1:answer:0", own)).status, 200)
        XCTAssertEqual(sent, ["POST http://127.0.0.1:2399/canvases/c1/todos/done p1", "GET http://127.0.0.1:2399/canvases/c1/todos/transitions?id=t1:answer:0 p1"])
        XCTAssertEqual(desk.answer(Request("GET", "/canvases/c1/todos/transitions?id=x", ["host": "127.0.0.1:1"])).status, 403, "only our own page")
        XCTAssertEqual(desk.answer(Request("POST", "/canvases/c1/undo", own)).status, 404, "nothing else of the canvas")
        XCTAssertEqual(sent.count, 2)
    }

    func testAPastedPictureOfAnotherToolIsKeptHere() {
        let headers = ["host": "127.0.0.1:1", "x-starscream-token": "secret", "x-sutragana-project": "starscream", "content-type": "image/png"]
        let saved = desk.answer(Request("POST", "/images", headers, Data("png".utf8)))
        let path = JSON.row(saved.body)!.text("path"), name = (path as NSString).lastPathComponent
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
        XCTAssertEqual(desk.answer(Request("GET", "/images/\(name)?project=starscream", ["host": "127.0.0.1:1"])).body, Data("png".utf8))
    }

    func testARequestIsShownWhole() {
        XCTAssertEqual(Cards.request("Edit", ["file_path": "/a.py", "old_string": "x", "new_string": "y"]), "`/a.py`\n\n```diff\n- x\n+ y\n```")
        XCTAssertEqual(Cards.fenced("a ``` b", "sh"), "````sh\na ``` b\n````")
        XCTAssertEqual(Cards.kind("Hi\n```sutragana-questions\n[]\n```", failed: false), "input_needed")
    }

    func testAModelHasItsSutraganaColour() {
        var colours = ModelColours()
        colours.seed = "rx0c094s0y"
        XCTAssertEqual(colours.colour("codex", "gpt-6.3-astra"), "#d19347")
        colours.overrides = ["claude:opus": "#9a244f"]
        XCTAssertEqual(colours.colour("claude", ModelColours.alias("claude-opus-5-6")), "#9a244f")
    }
}
