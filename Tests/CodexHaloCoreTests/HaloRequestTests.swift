import Foundation
import Testing
@testable import CodexHaloCore

@Test func acceptsLocalHaloPost() {
    let data = Data("POST /halo HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".utf8)
    #expect(HaloRequest.accepts(data))
}

@Test func readsApplicationBundleIdentifier() {
    let data = Data(
        "POST /halo?app=com.anthropic.claudefordesktop HTTP/1.1\r\n\r\n".utf8
    )
    #expect(HaloRequest.accepts(data))
    #expect(
        HaloRequest.applicationBundleIdentifier(data)
            == "com.anthropic.claudefordesktop"
    )
}

@Test func rejectsOtherRoutesAndMethods() {
    #expect(!HaloRequest.accepts(Data("GET /halo HTTP/1.1\r\n\r\n".utf8)))
    #expect(!HaloRequest.accepts(Data("POST /other HTTP/1.1\r\n\r\n".utf8)))
}

@Test func producesExpectedStatus() {
    let accepted = String(decoding: HaloRequest.response(accepted: true), as: UTF8.self)
    let rejected = String(decoding: HaloRequest.response(accepted: false), as: UTF8.self)
    #expect(accepted.contains("204 No Content"))
    #expect(rejected.contains("404 Not Found"))
}
