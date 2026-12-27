import Testing
@testable import BetterFinder

@MainActor
@Suite struct AppPresenceTests {
    @Test func commandQOnlyClosesTheWindowsWithoutAnIcon() {
        #expect(AppPresence.staysRunning(hasIcon: false, isChosenInMenu: false, isAskedByEvent: false))
        #expect(!AppPresence.staysRunning(hasIcon: true, isChosenInMenu: false, isAskedByEvent: false))
    }

    @Test func aMenuReallyQuits() {
        #expect(!AppPresence.staysRunning(hasIcon: false, isChosenInMenu: true, isAskedByEvent: false))
    }

    /// The end of the session must never wait for BetterFinder.
    @Test func macOSIsNeverRefused() {
        #expect(!AppPresence.staysRunning(hasIcon: false, isChosenInMenu: false, isAskedByEvent: true))
    }
}
