import Testing
@testable import CodexHaloCore

@Test func choosesMostRecentClientOfTheSession() {
    let listing = "10 /dev/ttys1 a\n30 /dev/ttys2 b\n20 /dev/ttys3 a"
    #expect(TmuxClients.choose(listing: listing, session: "a") == "/dev/ttys3")
}

@Test func fallsBackToMostRecentClientWhenSessionIsDetached() {
    let listing = "10 /dev/ttys1 a\n30 /dev/ttys2 b"
    #expect(TmuxClients.choose(listing: listing, session: "c") == "/dev/ttys2")
}

@Test func keepsSessionNamesWithSpaces() {
    #expect(TmuxClients.choose(listing: "5 /dev/ttys4 my work", session: "my work") == "/dev/ttys4")
    #expect(TmuxClients.choose(listing: "", session: "a") == nil)
}
