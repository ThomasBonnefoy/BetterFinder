import Foundation
import Testing
@testable import BetterFinderCore

@Suite struct OpenRequestTests {
    /// root/Folder/inside.txt, root/notes.txt, root/Thing.app/Contents, root/link -> Folder
    private func makeTree() throws -> URL {
        let files = FileManager.default
        let root = files.temporaryDirectory
            .appending(path: "OpenRequestTests-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        try files.createDirectory(at: root.appending(path: "Folder"), withIntermediateDirectories: true)
        try files.createDirectory(at: root.appending(path: "Thing.app/Contents"), withIntermediateDirectories: true)
        try Data().write(to: root.appending(path: "Folder/inside.txt"))
        try Data().write(to: root.appending(path: "notes.txt"))
        try files.createSymbolicLink(
            at: root.appending(path: "link"), withDestinationURL: root.appending(path: "Folder"))
        return root
    }

    @Test func aFolderIsShownItself() throws {
        let root = try makeTree()
        let request = try #require(OpenRequest(url: root.appending(path: "Folder")))
        #expect(request.folder.path == root.appending(path: "Folder").path)
        #expect(request.item == nil)
    }

    @Test func aFileIsShownInItsFolderAndSelected() throws {
        let root = try makeTree()
        let file = root.appending(path: "notes.txt")
        let request = try #require(OpenRequest(url: file))
        #expect(request.folder.path == root.path)
        #expect(request.item?.path == file.path)
    }

    @Test func aPackageIsAFileNotAFolder() throws {
        let root = try makeTree()
        let app = root.appending(path: "Thing.app")
        let request = try #require(OpenRequest(url: app))
        #expect(request.folder.path == root.path)
        #expect(request.item?.path == app.path)
    }

    @Test func aLinkToAFolderShowsTheFolder() throws {
        let root = try makeTree()
        let request = try #require(OpenRequest(url: root.appending(path: "link")))
        #expect(request.folder.path == root.appending(path: "Folder").path)
        #expect(request.item == nil)
    }

    @Test func missingItemsAndOtherSchemesAskForNothing() throws {
        let root = try makeTree()
        #expect(OpenRequest(url: root.appending(path: "nothing")) == nil)
        #expect(OpenRequest(url: URL(string: "https://example.com")!) == nil)
    }

    @Test func severalURLsKeepTheirOrderAndDropRepeats() throws {
        let root = try makeTree()
        let a = root.appending(path: "Folder")
        let b = root.appending(path: "notes.txt")
        let requests = OpenRequest.requests(from: [a, b, a, root.appending(path: "nothing")])
        #expect(requests.count == 2)
        #expect(requests[0].folder.path == a.path)
        #expect(requests[1].item?.path == b.path)
    }
}
