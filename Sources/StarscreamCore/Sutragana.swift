import Foundation

/// Sutragana as a client of the desk. Its answers live in its own database, so we ask it for a card's text and hand replies back to it.
struct Sutragana {
    typealias Send = (_ request: URLRequest, _ headOnly: Bool) -> (status: Int, type: String, body: Data)?
    static let home = "http://127.0.0.1:2342"
    var send: Send = Sutragana.fetch

    /// The backend that an event names, on this Mac only.
    static func base(_ url: String) -> String {
        url.matches(#"\Ahttp://127\.0\.0\.1:\d{1,5}\z"#) ? url : home
    }

    private func call(_ url: String, _ path: String, method: String = "GET", project: String = "", type: String = "application/json",
                      body: Data? = nil, timeout: TimeInterval = 3, headOnly: Bool = false) -> (status: Int, type: String, body: Data)? {
        guard let target = URL(string: Self.base(url) + path) else { return nil }
        var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(project, forHTTPHeaderField: "X-Sutragana-Project")
        if body != nil { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        return send(request, headOnly)
    }

    /// The card of each event, in order: nil when Sutragana has none for it. The whole answer is nil when Sutragana does not run.
    func cards(_ events: [Event]) -> [Row?]? {
        guard let first = events.first,
              let answer = call(first.url, "/starscream/cards", method: "POST", body: JSON.data(["events": events.map(\.row)])), answer.status == 200,
              let cards = JSON.row(answer.body)?["cards"] as? [Any], cards.count == events.count else { return nil }
        return cards.map { $0 as? Row }
    }

    /// Asks in the card's own canvas. It returns when the reply starts, because the backend finishes it without us.
    func reply(_ event: Event, card: Row, text: String, branch: Bool) throws {
        let id = String((0..<8).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! })
        var body: Row = ["content": text, "canvas_id": event.session, "is_branch": branch, "stream_id": id, "reserved_id": id, "auto_branch": true]
        if !event.turn.isEmpty { body["parent_id"] = event.turn }
        if !card.text("provider").isEmpty, !card.text("model").isEmpty { (body["provider"], body["model"]) = (card.text("provider"), card.text("model")) }
        guard let answer = call(event.url, "/message/stream", method: "POST", project: event.project, body: JSON.data(body), timeout: 30, headOnly: true) else {
            throw Refusal("Sutragana is not running. Open it to reply")
        }
        guard answer.status == 200 else {
            throw Refusal(JSON.row(answer.body)?["detail"] as? String ?? "Sutragana refused the reply")
        }
    }

    /// The link that brings the window of a canvas forward, or opens one (Sutragana, AppDelegate.swift).
    static func link(_ event: Event) -> String {
        var parts = URLComponents()
        (parts.scheme, parts.host, parts.path) = ("sutragana", "canvas", "/\(event.session)")
        parts.queryItems = [URLQueryItem(name: "project", value: event.project.isEmpty ? "library" : event.project)]
            + (event.turn.isEmpty ? [] : [URLQueryItem(name: "turn", value: event.turn)])
        return parts.string ?? "sutragana://canvas"
    }

    /// Passes a request of the card page on: pictures, file links, todos and fence extensions of Sutragana's own answers.
    func forward(_ request: Request, project: String, url: String = "", timeout: TimeInterval = 10) -> Response? {
        call(url, request.target, method: request.method, project: project, type: request.headers["content-type"] ?? "application/json",
             body: request.method == "GET" ? nil : request.body, timeout: timeout).map { Response(status: $0.status, type: $0.type, body: $0.body) }
    }

    // MARK: Network

    /// One request, on the caller's thread. With `headOnly` a good answer ends at its first bytes.
    private static func fetch(_ request: URLRequest, headOnly: Bool) -> (status: Int, type: String, body: Data)? {
        let transfer = Transfer(headOnly: headOnly)
        let session = URLSession(configuration: .ephemeral, delegate: transfer, delegateQueue: nil)
        session.dataTask(with: request).resume()
        transfer.done.wait()
        session.invalidateAndCancel()
        return transfer.status.map { ($0, transfer.type, transfer.body) }
    }

    private final class Transfer: NSObject, URLSessionDataDelegate {
        let headOnly: Bool, done = DispatchSemaphore(value: 0)
        var status: Int?, type = "application/json", body = Data()
        init(headOnly: Bool) { self.headOnly = headOnly }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            status = (response as? HTTPURLResponse)?.statusCode
            type = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? type
            completionHandler(headOnly && status == 200 ? .cancel : .allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { body += data }
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if error != nil, !(headOnly && status == 200) { status = nil }
            done.signal()
        }
    }
}
