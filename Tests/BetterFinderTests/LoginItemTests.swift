import AppKit
import Testing
@testable import BetterFinder

@MainActor
@Suite struct LoginItemTests {
    @Test func onlyACopyInApplicationsCanBeAskedFor() {
        #expect(LoginItem.isInstalled(URL(filePath: "/Applications/BetterFinder.app")))
        #expect(LoginItem.isInstalled(URL(filePath: "/Applications/Outils/BetterFinder.app")))
        #expect(LoginItem.isInstalled(.homeDirectory.appending(path: "Applications/BetterFinder.app")))
        #expect(!LoginItem.isInstalled(.homeDirectory.appending(path: "Dev/BetterFinder/dist/BetterFinder.app")))
        #expect(!LoginItem.isInstalled(URL(filePath: "/ApplicationsOld/BetterFinder.app")))
    }

    @Test func stateFollowsWhatMacOSAnswers() {
        #expect(LoginItem.state(for: .enabled, isInstalled: true) == .on)
        #expect(LoginItem.state(for: .requiresApproval, isInstalled: true) == .needsApproval)
        #expect(LoginItem.state(for: .notRegistered, isInstalled: true) == .off)
        #expect(LoginItem.state(for: .notFound, isInstalled: true) == .off)
        #expect(LoginItem.state(for: .notFound, isInstalled: false) == .notInstalled)
        // It must stay possible to turn it off from any copy.
        #expect(LoginItem.state(for: .enabled, isInstalled: false) == .on)
    }

    @Test func onlyTheStartOfTheSessionIsQuiet() {
        #expect(LoginItem.isLaunch(openEvent(launchedAs: keyAELaunchedAsLogInItem)))
        #expect(!LoginItem.isLaunch(openEvent(launchedAs: nil)))
        #expect(!LoginItem.isLaunch(nil))
    }

    private func openEvent(launchedAs reason: AEKeyword?) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let reason {
            event.setParam(NSAppleEventDescriptor(enumCode: OSType(reason)), forKeyword: AEKeyword(keyAEPropData))
        }
        return event
    }
}
