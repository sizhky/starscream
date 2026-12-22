import Foundation
import Testing
@testable import CodexHaloCore

private let hookPath = "/Applications/Codex Halo.app/Contents/Resources/claude-halo-hook.sh"

@Test func addsClaudeHooksWithoutRemovingExistingHooks() throws {
    let input = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"old"}]}]}}"#.utf8)
    let output = try ClaudeHookInstaller.install(in: input, hookPath: hookPath)
    let root = try #require(JSONSerialization.jsonObject(with: output) as? [String: Any])
    let hooks = try #require(root["hooks"] as? [String: [[String: Any]]])
    #expect(hooks["Stop"]?.count == 2)
    #expect(hooks["Notification"]?.first?["matcher"] as? String == "permission_prompt")
    let text = String(decoding: output, as: UTF8.self)
    #expect(text.contains(#""command" : "old""#))
    #expect(text.contains("claude-halo-hook.sh' stop"))
    #expect(text.contains("claude-halo-hook.sh' permission"))
}

@Test func claudeHookInstallIsIdempotent() throws {
    let input = Data(#"{"hooks":{}}"#.utf8)
    let first = try ClaudeHookInstaller.install(in: input, hookPath: hookPath)
    let second = try ClaudeHookInstaller.install(in: first, hookPath: hookPath)
    #expect(first == second)
}

@Test func claudeHookInstallReplacesStaleScriptPath() throws {
    let stale = "'/Users/me/Applications/Codex Halo.app/Contents/Resources/claude-halo-hook.sh' stop"
    let input = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"\#(stale)"}]}]}}"#.utf8)
    let text = String(decoding: try ClaudeHookInstaller.install(in: input, hookPath: hookPath), as: UTF8.self)
    #expect(!text.contains("/Users/me/Applications"))
    #expect(text.contains("'\(hookPath)' stop"))
}
