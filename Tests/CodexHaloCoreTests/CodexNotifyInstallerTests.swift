import Foundation
import Testing
@testable import CodexHaloCore

@Test func wrapsExistingNotifier() throws {
    let config = """
    model = "gpt"
    notify = [
        "/old/notifier",
        "turn-ended",
        "--previous-notify",
        '["node","/old/hook.js"]',
    ]
    service_tier = "default"
    """
    let result = try CodexNotifyInstaller.install(
        in: config,
        triggerPath: "/Applications/Codex Halo.app/Contents/MacOS/CodexHaloTrigger"
    )
    #expect(result.contains("old"))
    #expect(result.contains(#""--previous-notify""#))
    #expect(result.contains("CodexHaloTrigger"))
    #expect(result.contains(#"service_tier = "default""#))
    #expect(!result.contains(#""\/Applications"#))
    #expect(result.contains(#"    "/old/notifier","#))
}

@Test func installIsIdempotent() throws {
    let first = try CodexNotifyInstaller.install(
        in: "model = \"gpt\"\n",
        triggerPath: "/tmp/CodexHaloTrigger"
    )
    let second = try CodexNotifyInstaller.install(
        in: first,
        triggerPath: "/tmp/CodexHaloTrigger"
    )
    #expect(first == second)
}

@Test func replacesStaleTriggerPath() throws {
    let config = #"""
    notify = [
        "/other/notifier",
        "--previous-notify",
        "[\"/Users/me/Applications/Codex Halo.app/Contents/MacOS/CodexHaloTrigger\"]",
    ]
    """#
    let output = try CodexNotifyInstaller.install(
        in: config,
        triggerPath: "/Applications/Codex Halo.app/Contents/MacOS/CodexHaloTrigger"
    )
    #expect(output.contains(#"[\"/Applications/Codex Halo.app/Contents/MacOS/CodexHaloTrigger\"]"#))
    #expect(!output.contains("/Users/me"))
}
