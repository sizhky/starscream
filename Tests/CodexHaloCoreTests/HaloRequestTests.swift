import Foundation
import Testing
@testable import CodexHaloCore

@Test func acceptsLocalHaloPost() {
    let data = Data("POST /halo HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".utf8)
    #expect(HaloRequest.event(data) == .show(bundleIdentifier: nil, source: nil, label: nil))
}

@Test func readsApplicationBundleIdentifier() {
    let data = Data(
        "POST /halo?app=com.anthropic.claudefordesktop HTTP/1.1\r\n\r\n".utf8
    )
    #expect(
        HaloRequest.event(data)
            == .show(bundleIdentifier: "com.anthropic.claudefordesktop", source: nil, label: nil)
    )
}

@Test func readsSourceAndEncodedLabel() {
    let label = "2:1.1 a&b=c · ~/Code"
    let encoded = label.addingPercentEncoding(
        withAllowedCharacters: HaloRequest.queryValueAllowed
    )!
    let data = Data("POST /halo?app=iterm&source=%2512&label=\(encoded) HTTP/1.1\r\n\r\n".utf8)
    #expect(HaloRequest.event(data) == .show(bundleIdentifier: "iterm", source: "%12", label: label))
}

@Test func readsDismissSource() {
    let data = Data("POST /halo/dismiss?source=%2512 HTTP/1.1\r\n\r\n".utf8)
    #expect(HaloRequest.event(data) == .dismiss(source: "%12"))
    #expect(HaloRequest.event(Data("POST /halo/dismiss HTTP/1.1\r\n\r\n".utf8)) == nil)
}

@Test func rejectsOtherRoutesAndMethods() {
    #expect(HaloRequest.event(Data("GET /halo HTTP/1.1\r\n\r\n".utf8)) == nil)
    #expect(HaloRequest.event(Data("POST /other HTTP/1.1\r\n\r\n".utf8)) == nil)
}

@Test func producesExpectedStatus() {
    let accepted = String(decoding: HaloRequest.response(accepted: true), as: UTF8.self)
    let rejected = String(decoding: HaloRequest.response(accepted: false), as: UTF8.self)
    #expect(accepted.contains("204 No Content"))
    #expect(rejected.contains("404 Not Found"))
}

@Test func readsEventKind() {
    let data = Data("POST /halo?app=a&event=failed HTTP/1.1\r\n\r\n".utf8)
    #expect(HaloRequest.event(data) == .show(bundleIdentifier: "a", source: nil, label: nil, kind: .failed))
}

@Test func readsColor() {
    let data = Data("POST /halo?app=dev.sizhky.sutragana&event=input_needed&color=%237ad151 HTTP/1.1\r\n\r\n".utf8)
    #expect(HaloRequest.event(data) == .show(
        bundleIdentifier: "dev.sizhky.sutragana", source: nil, label: nil, kind: .inputNeeded, color: "#7ad151"
    ))
}
