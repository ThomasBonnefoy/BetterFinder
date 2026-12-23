import Testing
@testable import BetterFinderCore

@Suite struct FinderReplacementTests {
    private let replacement = FinderReplacement(ownBundleID: "com.example.BetterFinder")

    @Test func onWhenBothSettingsNameBetterFinder() {
        #expect(replacement.state(folderHandler: "com.example.BetterFinder", fileViewer: "com.example.BetterFinder") == .on)
    }

    @Test func offWhenNeitherDoes() {
        #expect(replacement.state(folderHandler: "com.apple.finder", fileViewer: nil) == .off)
        #expect(replacement.state(folderHandler: nil, fileViewer: nil) == .off)
    }

    @Test func tellsWhichOneWhenOnlyOneDoes() {
        #expect(replacement.state(folderHandler: "com.example.BetterFinder", fileViewer: nil) == .foldersOnly)
        #expect(replacement.state(folderHandler: "com.apple.finder", fileViewer: "com.example.BetterFinder") == .revealOnly)
    }

    @Test func restoringGoesBackToTheFinder() {
        #expect(replacement.restoredFolderHandler == "com.apple.finder")
        #expect(replacement.restoredFileViewer == nil)
    }
}
