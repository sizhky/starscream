import Testing
@testable import CodexHaloCore

@Test func findsEachPresetByItsStoredIdentifier() {
    for preset in HaloShortcut.presets {
        #expect(HaloShortcut.preset(id: preset.id) == preset)
    }
}

@Test func reportsNoPresetForTheOffIdentifier() {
    #expect(HaloShortcut.preset(id: HaloShortcut.offID) == nil)
}
