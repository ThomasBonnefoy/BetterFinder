import BetterFinderCore
import Foundation
import Testing
@testable import BetterFinder

@MainActor
struct ServicePinStoreTests {
    private let catalog = [
        ServiceEntry(menuName: "Uninstall", title: "Uninstall", provider: "Cleaner",
                     fileTypes: ["com.apple.application-bundle"]),
        ServiceEntry(menuName: "Send", title: "Send", provider: "Chat", fileTypes: []),
    ]

    @Test func pinsAreSavedAndOnlyOfferedForFilesTheyTake() throws {
        let suite = "ServicePinStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ServicePinStore(defaults: defaults, load: { catalog })
        store.setPinned(true, "Send")
        store.setPinned(true, "Uninstall")

        let folder = [FileManager.default.temporaryDirectory]
        #expect(store.pinned(for: folder).map(\.menuName) == ["Send"])

        let reopened = ServicePinStore(defaults: defaults, load: { catalog })
        #expect(reopened.pinned == ["Send", "Uninstall"])
        reopened.setPinned(false, "Send")
        #expect(reopened.pinned == ["Uninstall"])
    }
}
