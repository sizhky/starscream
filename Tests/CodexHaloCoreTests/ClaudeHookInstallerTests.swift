import Foundation
import Testing
@testable import CodexHaloCore

@Test func addsClaudeStopHookWithoutRemovingExistingHooks() throws {
    let input = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"old"}]}]}}"#.utf8)
    let output = try ClaudeHookInstaller.install(
        in: input,
        triggerPath: "/Applications/Codex Halo.app/Contents/MacOS/CodexHaloTrigger",
        bundleIdentifier: "com.anthropic.claudefordesktop"
    )
    let text = String(decoding: output, as: UTF8.self)
    #expect(text.contains(#""command" : "old""#))
    #expect(text.contains("CodexHaloTrigger"))
    #expect(text.contains("com.anthropic.claudefordesktop"))
}

@Test func claudeHookInstallIsIdempotent() throws {
    let input = Data(#"{"hooks":{}}"#.utf8)
    let first = try ClaudeHookInstaller.install(
        in: input,
        triggerPath: "/tmp/CodexHaloTrigger",
        bundleIdentifier: "com.anthropic.claudefordesktop"
    )
    let second = try ClaudeHookInstaller.install(
        in: first,
        triggerPath: "/tmp/CodexHaloTrigger",
        bundleIdentifier: "com.anthropic.claudefordesktop"
    )
    #expect(first == second)
}
