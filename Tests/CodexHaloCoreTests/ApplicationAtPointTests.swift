import CoreGraphics
import Testing
@testable import CodexHaloCore

@Test func topUntrackedWindowDoesNotCountAsTrackedApplicationInteraction() {
    let point = CGPoint(x: 50, y: 50)
    let windows = [
        applicationWindow(processIdentifier: 1),
        applicationWindow(processIdentifier: 2),
    ]

    let application = applicationAtPoint(
        point,
        windows: windows,
        applicationsByProcess: [2: "claude"]
    )

    #expect(application == nil)
}

@Test func topTrackedWindowCountsAsTrackedApplicationInteraction() {
    let application = applicationAtPoint(
        CGPoint(x: 50, y: 50),
        windows: [applicationWindow(processIdentifier: 2)],
        applicationsByProcess: [2: "claude"]
    )

    #expect(application == "claude")
}

private func applicationWindow(
    processIdentifier: pid_t
) -> [String: Any] {
    [
        kCGWindowOwnerPID as String: processIdentifier,
        kCGWindowLayer as String: 0,
        kCGWindowBounds as String: [
            "X": 0,
            "Y": 0,
            "Width": 100,
            "Height": 100,
        ],
    ]
}
