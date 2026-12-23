import Testing
@testable import BetterFinder

@MainActor
@Suite struct AppPresenceTests {
    @Test func commandQOnlyClosesTheWindowsWithoutAnIcon() {
        #expect(AppPresence.staysRunning(hasIcon: false, isChosenInDockMenu: false, isAskedByEvent: false))
        #expect(!AppPresence.staysRunning(hasIcon: true, isChosenInDockMenu: false, isAskedByEvent: false))
    }

    @Test func theDockMenuReallyQuits() {
        #expect(!AppPresence.staysRunning(hasIcon: false, isChosenInDockMenu: true, isAskedByEvent: false))
    }

    /// The end of the session must never wait for BetterFinder.
    @Test func macOSIsNeverRefused() {
        #expect(!AppPresence.staysRunning(hasIcon: false, isChosenInDockMenu: false, isAskedByEvent: true))
    }
}
