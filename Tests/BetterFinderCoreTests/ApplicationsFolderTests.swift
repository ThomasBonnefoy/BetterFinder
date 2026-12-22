import Foundation
import Testing
@testable import BetterFinderCore

@Suite struct ApplicationsFolderTests {
    @Test func applicationsShowsTheSystemAppsToo() throws {
        let listing = try DirectoryLoader.loadSync(URL(filePath: "/Applications"))
        let paths = listing.items.map(\.url.path)
        #expect(paths.contains("/System/Applications/TextEdit.app"))
        #expect(listing.items.filter { $0.url.lastPathComponent == "Utilities" }.count == 1)
    }

    @Test func utilitiesShowsTheSystemToolsToo() throws {
        let listing = try DirectoryLoader.loadSync(URL(filePath: "/Applications/Utilities"))
        #expect(listing.items.contains { $0.url.lastPathComponent == "Terminal.app" })
    }

    @Test func safariIsShownAndIsAnApp() throws {
        let listing = try DirectoryLoader.loadSync(URL(filePath: "/Applications"))
        let safari = try #require(listing.items.first { $0.url.lastPathComponent == "Safari.app" })
        #expect(!safari.isHidden)
        #expect(!safari.isBrowsable)
    }

    @Test func otherFoldersHaveNoCompanion() {
        #expect(DirectoryLoader.companion(of: URL(filePath: "/Users")) == nil)
    }

    @Test func aSearchInApplicationsFindsSystemApps() async {
        var found: [String] = []
        for await batch in FolderSearch.results(in: URL(filePath: "/Applications"), query: "textedit", showHidden: false) {
            found += batch.map(\.url.path)
        }
        #expect(found.contains("/System/Applications/TextEdit.app"))
    }
}
